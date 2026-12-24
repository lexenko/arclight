import ArclightCore
import Foundation

extension MCPServer {
    func editorFrameTool() -> Tool {
        Tool(
            name: "editor_frame",
            description:
                "Render this scene in Arclight’s viewer and timeline offscreen. No desktop or chat. Save a PNG still or a silent MP4 moving the playhead forward or backward. Use the returned src in an image layer.",
            schema: schema(
                [
                    "scene": prop("string"), "time": prop("number", "Seconds in this scene"),
                    "name": prop("string", "New .png or .mp4 asset name"),
                    "end_time": prop("number", "MP4 last frame in scene seconds. Can precede time."),
                    "duration": prop("number", "MP4 length 0.1–4 seconds at 30 fps."),
                ], required: ["scene", "time", "name"])
        ) { [unowned self] a in
            let store = try requireStore()
            let scene = try store.scene(try a.str("scene"))
            let name = try SafeName.fileName(try a.str("name"))
            guard let time = a["time"]?.double, time >= 0, time < scene.duration else {
                throw ToolError("Use a time inside the scene.")
            }
            let ext = (name as NSString).pathExtension.lowercased()
            var clip: (end: Double, frames: Int)?
            if ext == "mp4" {
                guard let end = a["end_time"]?.double, end >= 0, end < scene.duration,
                    let duration = a["duration"]?.double, (0.1...4).contains(duration)
                else { throw ToolError("MP4 needs end_time within the scene and duration between 0.1 and 4s.") }
                clip = (end, Int((duration * 30).rounded()))
            } else if ext != "png" || a["end_time"] != nil || a["duration"] != nil {
                throw ToolError("Use .png for a still, .mp4 with end_time and duration for motion.")
            }

            // Only a clean copy goes into the offscreen editor. In particular, never mount the
            // user's live document, chat, presence, annotations or history in the capture process.
            let copy = try CleanProject(project: store.url, previewScene: scene.id)
            guard copy.mediaBytes <= 512 * 1024 * 1024 else {
                throw ToolError("Editor frames support up to 512 MiB of referenced scene media.")
            }
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: folder) }
            let project = folder.appendingPathComponent("Cut.arclight")
            let frame = folder.appendingPathComponent("Frame." + ext)
            try copy.write(to: project)
            try Self.renderEditorFrame(project: project, time: time, clip: clip, output: frame)
            let src = try store.importAsset(from: frame, name: name)
            if let clip { return text("src: \(src) 1920x1200 · \(clip.frames) frames at 30 fps · silent") }
            return text("src: \(src)\(rasterSummary(frame, inspect: false)) · \(scene.id) at \(time)s")
        }
    }

    private static func renderEditorFrame(
        project: URL, time: Double, clip: (end: Double, frames: Int)?, output: URL
    ) throws {
        let task = Process()
        task.executableURL = Bundle.main.executableURL
        task.arguments = [
            "snapshot", project.path, "--panel", "cut", "--time", String(time),
            "--size", "1440x900", "--out", output.path,
        ]
        if let clip {
            task.arguments?.append(contentsOf: ["--end-time", String(clip.end), "--frames", String(clip.frames)])
        }
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        task.terminationHandler = { _ in finished.signal() }
        try task.run()
        if finished.wait(timeout: .now() + 30) == .timedOut {
            if task.isRunning { task.terminate() }
            throw ToolError("The editor did not finish drawing the frame.")
        }
        guard task.terminationStatus == 0, (try output.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 0 else {
            throw ToolError("Unable to render the editor frame.")
        }
    }
}
