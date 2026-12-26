import AVFoundation
import Foundation

extension SceneAudio {
    public static func mux(
        video: URL, audio a: AudioRef, assets: URL?, sceneDuration: Double, output: URL, fileType: AVFileType
    ) throws {
        _ = try mux(
            video: video, clips: [a], assets: assets, sceneDuration: sceneDuration, output: output, fileType: fileType)
    }

    @discardableResult
    public static func mux(
        video: URL, clips: [AudioRef], assets: URL?, sceneDuration: Double, output: URL, fileType: AVFileType
    ) throws -> Bool {
        let picture = try MuxStream.video(video)
        var composition = AudioComposition()
        for clip in clips {
            try composition.add(clip, assets: assets, sceneDuration: sceneDuration)
        }
        guard let sound = try composition.stream() else { return false }
        // Preserve the input (even when it is also the destination) through
        // reader shutdown and writer finalization. A failed mux publishes nothing.
        try FileInstall.replace(output, fileExtension: fileType == .mov ? "mov" : "mp4") { stage in
            let writer = try AVAssetWriter(outputURL: stage, fileType: fileType)
            let streams = [picture, sound]
            defer { for stream in streams { stream.stop() } }
            for stream in streams { try stream.start(writer) }
            try writer.writeMovie(endingAt: CMTime(seconds: sceneDuration, preferredTimescale: 600)) {
                try MuxStream.transfer(streams, to: writer)
            }
        }
        return true
    }
}

private struct AudioComposition {
    private let composition = AVMutableComposition()
    private var tracks: [AVMutableCompositionTrack] = []
    private var inputs: [AVMutableAudioMixInputParameters] = []

    mutating func add(_ ref: AudioRef, assets: URL?, sceneDuration: Double) throws {
        let url = SceneAudio.url(ref, assets: assets)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw RenderError.setup("audio file not found: \(url.path)")
        }
        let asset = AVURLAsset(url: url)
        let (source, duration) = try blocking { () -> (AVAssetTrack, Double) in
            guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
                throw RenderError.setup("no audio in \(url.lastPathComponent)")
            }
            return (track, try await asset.load(.duration).seconds)
        }
        guard let placement = SceneAudio.placement(ref, fileDuration: duration, sceneDuration: sceneDuration),
            let track = composition.addMutableTrack(
                withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { return }
        func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 48000) }
        try track.insertTimeRange(
            CMTimeRange(start: time(placement.fileStart), duration: time(placement.length)), of: source,
            at: time(placement.at))
        let params = AVMutableAudioMixInputParameters(track: track)
        let gain = Float(ref.gain ?? 1)
        params.setVolume(gain, at: .zero)
        if let fade = ref.fadeIn, fade > 0 {
            params.setVolumeRamp(
                fromStartVolume: 0, toEndVolume: gain,
                timeRange: CMTimeRange(start: time(placement.at), duration: time(min(fade, placement.length))))
        }
        if let fade = ref.fadeOut, fade > 0 {
            let length = min(fade, placement.length)
            params.setVolumeRamp(
                fromStartVolume: gain, toEndVolume: 0,
                timeRange: CMTimeRange(start: time(placement.at + placement.length - length), duration: time(length)))
        }
        tracks.append(track)
        inputs.append(params)
    }

    func stream() throws -> MuxStream? {
        guard !tracks.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = inputs
        let output = AVAssetReaderAudioMixOutput(
            audioTracks: tracks,
            audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
                AVLinearPCMIsBigEndianKey: false,
            ])
        output.audioMix = mix
        let input = AVAssetWriterInput(
            mediaType: .audio,
            outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 192_000,
            ])
        return try MuxStream(asset: composition, output: output, input: input)
    }
}

/// Each output has its own reader, so a failed read can be distinguished from
/// the normal end of that track. Pass the encoded picture through untouched.
private struct MuxStream {
    private let reader: AVAssetReader
    private let output: AVAssetReaderOutput
    private let input: AVAssetWriterInput

    init(asset: AVAsset, output: AVAssetReaderOutput, input: AVAssetWriterInput) throws {
        reader = try AVAssetReader(asset: asset)
        guard reader.canAdd(output) else { throw RenderError.setup("reader rejected output") }
        reader.add(output)
        self.output = output
        self.input = input
        input.expectsMediaDataInRealTime = false
    }

    static func video(_ url: URL) throws -> MuxStream {
        let asset = AVURLAsset(url: url)
        let (track, format) = try blocking { () -> (AVAssetTrack, CMFormatDescription?) in
            guard let video = try await asset.loadTracks(withMediaType: .video).first else {
                throw RenderError.setup("missing video track")
            }
            return (video, try await video.load(.formatDescriptions).first)
        }
        return try MuxStream(
            asset: asset, output: AVAssetReaderTrackOutput(track: track, outputSettings: nil),
            input: AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: format))
    }

    func start(_ writer: AVAssetWriter) throws {
        guard writer.canAdd(input) else { throw RenderError.setup("writer rejected inputs") }
        writer.add(input)
        guard reader.startReading() else { throw reader.error ?? RenderError.setup("could not start mux") }
    }

    func stop() {
        if reader.status == .reading { reader.cancelReading() }
    }

    /// Feed whichever tracks have capacity. Waiting on one full track while
    /// the other is starved can stall interleaving. Check failures on each pass.
    static func transfer(_ streams: [MuxStream], to writer: AVAssetWriter) throws {
        var active = streams
        while !active.isEmpty {
            guard writer.status == .writing else { throw writer.error ?? RenderError.setup("mux failed") }
            var progressed = false
            for i in active.indices.reversed() {
                let stream = active[i]
                guard stream.input.isReadyForMoreMediaData else { continue }
                progressed = true
                if let sample = stream.output.copyNextSampleBuffer() {
                    guard stream.input.append(sample) else {
                        throw writer.error ?? RenderError.setup("mux failed")
                    }
                } else {
                    guard stream.reader.status == .completed else {
                        throw stream.reader.error ?? RenderError.setup("mux could not read source")
                    }
                    stream.input.markAsFinished()
                    active.remove(at: i)
                }
            }
            if !progressed { usleep(500) }
        }
    }
}
