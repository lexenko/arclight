extension AudioRef {
    func mixID(isReference: Bool) -> String { isReference ? "audio" : (id ?? src) }
}

extension Scene {
    /// Include silent and excluded clips so both sync and arc reports can
    /// explain why an expected ID is absent from the rendered stems.
    struct AudioDiagnostic: Sendable {
        let id: String
        let src: String
        let role: String?
        let muted: Bool
        let intensityExcluded: Bool
    }

    var audioDiagnostics: [AudioDiagnostic] {
        func entry(_ ref: AudioRef, isReference: Bool) -> AudioDiagnostic {
            AudioDiagnostic(
                id: ref.mixID(isReference: isReference), src: ref.src,
                role: ref.role ?? (isReference ? "voice" : "sfx"),
                muted: ref.mute == true || isStemMuted(for: ref, isReference: isReference),
                intensityExcluded: !isReference && !includesSound(ref))
        }
        var result: [AudioDiagnostic] = []
        if let audio { result.append(entry(audio, isReference: true)) }
        for ref in sounds ?? [] { result.append(entry(ref, isReference: false)) }
        return result
    }
}
