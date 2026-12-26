import ArclightCore
import Foundation

/// A small, closed vocabulary. A reply cannot supply a scene patch, property path,
/// asset, script, command, URL, or even the ID of another layer.
struct MomentEdit: Equatable, Sendable {
    static let replyByteLimit = 8192
    static let operationLimit = 64

    let slot: Int
    let operation: String
    let value: Double

    static func parse(_ reply: String, targetCount: Int) throws -> [Self] {
        guard reply.utf8.count <= replyByteLimit,
            case .array(let rows) = try? JSONDecoder().decode(JSONValue.self, from: Data(reply.utf8)),
            rows.count <= operationLimit
        else { throw MomentError.unsupported }
        guard !rows.isEmpty else { throw MomentError.noChange }
        return try rows.map { row in
            guard case .array(let fields) = row, fields.count == 3,
                case .number(let slot) = fields[0], let index = Int(exactly: slot), index > 0, index <= targetCount,
                case .string(let op) = fields[1], case .number(let value) = fields[2], value.isFinite
            else { throw MomentError.unsupported }
            return Self(slot: index, operation: op, value: value)
        }
    }
}

enum MomentError: Error, LocalizedError {
    case unsupported, noChange, conflict, busy, unavailable, failed, save, longPassage, media, preview, tooMany

    var errorDescription: String? {
        switch self {
        case .media: "The mix contains missing audio. Restore the files and try again."
        case .preview: "The audio players couldn’t prepare this passage."
        case .unsupported: "That edit exceeds the selection or its limits. Try a smaller change."
        case .noChange: "No changes to preview. Try a different direction."
        case .conflict: "The scene changed. Start a new preview to use the latest version."
        case .busy: "Finish the current edit or Chat turn first."
        case .unavailable: "Choose a connected API or Codex in Chat settings, or try a local edit."
        case .failed: "The model couldn’t complete this edit. Check your connection and try again."
        case .save: "Couldn’t save this revision. Check the project on disk before trying again."
        case .tooMany: "Select up to \(MomentScope.targetLimit) layers and sounds."
        case .longPassage: "Mark a passage up to 30 seconds long for this extended scene."
        }
    }
}

struct MomentRequest: Sendable {
    static let instructionLimit = 2000

    let scope: MomentScope
    let before: Scene
    let project: Project
    let time: Double
    let audioInputs: [String: AssetRevision?]

    /// The dry-run and the commit both use this constructor. Neither path calls
    /// edit(grow:), which would also retime followed audio and extend the scene.
    func preview(_ edits: [MomentEdit], source: String) throws -> MomentProposal {
        var after = before
        var changes = [String]()
        var animation: ClosedRange<Double>?
        var touched = [Int: Set<String>]()
        let fps = before.fps ?? project.fps
        guard !edits.isEmpty, edits.count <= MomentEdit.operationLimit else { throw MomentError.noChange }
        for edit in edits {
            guard edit.slot > 0, edit.slot <= scope.editable.count, edit.value.isFinite else {
                throw MomentError.unsupported
            }
            let target = scope.editable[edit.slot - 1]
            var fields = touched[edit.slot, default: []]
            let description: String
            guard scope.kind != .unmarked else { throw MomentError.unsupported }
            if target.role == nil {
                guard let index = after.nodes.firstIndex(where: { $0.id == target.id }) else {
                    throw MomentError.conflict
                }
                description = try edit.apply(
                    to: &after.nodes[index], fields: &fields, span: target.span, time: time, fps: fps,
                    animation: &animation)
            } else {
                guard case .passage(let range) = scope.kind, let role = target.role,
                    role == .sfx || role == .music,
                    range.contains(
                        start: target.span.lowerBound, end: target.span.upperBound, duration: before.duration),
                    var list = after.sounds, let index = list.firstIndex(where: { $0.id == target.id }),
                    list[index].role == role.rawValue,
                    list.filter({ $0.id == target.id }).count == 1
                else { throw MomentError.conflict }
                description = try edit.apply(to: &list[index], fields: &fields, span: target.span)
                after.sounds = list
            }
            touched[edit.slot] = fields
            let label = scope.mixed ? "\(target.label) · \(target.name)" : target.name
            changes.append(scope.editable.count == 1 ? description : "\(label) · \(description)")
        }
        guard after != before else { throw MomentError.noChange }
        let existing = Validator.validate(before)
        guard Validator.validate(after).allSatisfy({ existing.contains($0) }) else { throw MomentError.unsupported }
        return MomentProposal(
            request: self, after: after, changes: changes, source: source, animation: animation,
            changesAudio: before.sounds != after.sounds, changesPicture: before.nodes != after.nodes)
    }
}

struct MomentProposal: Sendable {
    let request: MomentRequest
    let after: Scene
    let changes: [String]
    let source: String
    let animation: ClosedRange<Double>?

    var scope: MomentScope { request.scope }
    let changesAudio: Bool
    let changesPicture: Bool

    var playbackWindow: ClosedRange<Double>? {
        guard !changesAudio, let animation, let span = scope.window else { return scope.window }
        let start = max(span.lowerBound, animation.lowerBound - 0.25)
        return start...min(span.upperBound, animation.upperBound + 0.6)
    }

    func cue(fps: Double) -> Double? {
        if changesAudio, let span = playbackWindow {
            let starts = scope.editable.filter {
                $0.role != nil && request.before.sound($0.id) != after.sound($0.id)
            }.map(\.cue)
            let first = min(starts.min() ?? span.lowerBound, animation?.lowerBound ?? span.upperBound)
            return max(span.lowerBound, min(span.upperBound, first - 0.3))
        }
        guard let animation else { return nil }
        let t = animation.lowerBound + (animation.upperBound - animation.lowerBound) * 0.4
        return AnimationPresets.snap(t, fps)
    }
}

private extension MomentEdit {
    func apply(to ref: inout AudioRef, fields: inout Set<String>, span: ClosedRange<Double>) throws -> String {
        guard fields.insert(operation).inserted else { throw MomentError.unsupported }
        switch operation {
        case "gainDB" where (-18...6).contains(value):
            let newGain = (ref.gain ?? 1) * pow(10, value / 20)
            guard newGain > 0, newGain <= 4 else { throw MomentError.unsupported }
            if value != 0 { ref.gain = newGain }
            return String(format: "Level  %+.1f dB", value)
        case "pan" where (-100...100).contains(value):
            if value != (ref.pan ?? 0) * 100 { ref.pan = value / 100 }
            return value == 0
                ? "Pan  Center" : String(format: "Pan  %.0f%% %@", abs(value), value < 0 ? "left" : "right")
        case "fadeIn", "fadeOut":
            guard (0...min(4, span.upperBound - span.lowerBound)).contains(value) else {
                throw MomentError.unsupported
            }
            let fadeIn = operation == "fadeIn"
            if fadeIn { ref.fadeIn = value == 0 ? nil : value } else { ref.fadeOut = value == 0 ? nil : value }
            return (fadeIn ? "Fade in  " : "Fade out  ") + String(format: "%.0f ms", value * 1000)
        default: throw MomentError.unsupported
        }
    }

    func apply(
        to node: inout Node, fields: inout Set<String>, span: ClosedRange<Double>, time: Double, fps: Double,
        animation: inout ClosedRange<Double>?
    ) throws -> String {
        if ["fadeIn", "fadeOut", "slideUp", "pulse", "scalePop"].contains(operation),
            let preset = AnimationPresets.preset(operation), preset.applies(node), value == 1
        {
            let latest = span.upperBound - preset.duration
            guard fields.insert("preset").inserted, latest >= span.lowerBound else { throw MomentError.unsupported }
            let start: Double
            switch preset.group {
            case .entrance: start = span.lowerBound
            case .exit: start = latest
            case .emphasis: start = min(max(time, span.lowerBound), latest)
            }
            let end = start + preset.duration
            animation = min(start, animation?.lowerBound ?? start)...max(end, animation?.upperBound ?? end)
            let patch = preset.make(node, start - (node.start ?? 0), fps)
            for (key, prop) in patch {
                guard fields.insert(key).inserted else { throw MomentError.unsupported }
                if case .expr = node.props[key] { throw MomentError.unsupported }
                node.props[key] = prop
            }
            let label = operation == "fadeIn" ? "Fade in" : operation == "fadeOut" ? "Fade out" : preset.title
            return label + String(format: "  %.1f s at %.2f s", preset.duration, start)
        }

        let key: String
        let description: String
        switch operation {
        case "moveX", "moveY":
            guard (-500...500).contains(value) else { throw MomentError.unsupported }
            key = operation == "moveX" ? "x" : "y"
            description = String(format: "Move %@  %+.1f px", key.uppercased(), value)
        case "rotate" where (-180...180).contains(value):
            key = "rotation"
            description = String(format: "Rotate  %+.1f°", value)
        case "scale" where (25...250).contains(value):
            key = "scale"
            description = String(format: "Scale to  %g%%", value)
        case "opacity" where (0...100).contains(value):
            key = "opacity"
            description = String(format: "Opacity to  %g%% of current", value)
        default: throw MomentError.unsupported
        }
        guard fields.insert(key).inserted else { throw MomentError.unsupported }
        let multiply = key == "scale" || key == "opacity"
        func transform(_ original: JSONValue) throws -> JSONValue {
            if key == "scale", case .array(let vector) = original, (2...3).contains(vector.count) {
                return .array(
                    try vector.map { item in
                        guard case .number = item else { throw MomentError.unsupported }
                        return try transform(item)
                    })
            }
            guard case .number(let number) = original else { throw MomentError.unsupported }
            let adjusted = multiply ? number * (value / 100) : number + value
            guard adjusted.isFinite else { throw MomentError.unsupported }
            return .number(adjusted)
        }
        let original = node.props[key] ?? .value(.number(multiply ? 1 : 0))
        let changed: Prop
        switch original {
        case .value(let scalar): changed = .value(try transform(scalar))
        case .keys(let keys):
            changed = .keys(try keys.map { Keyframe(t: $0.t, v: try transform($0.v), ease: $0.ease) })
        case .expr: throw MomentError.unsupported
        }
        if original != changed { node.props[key] = changed }
        return description
    }
}
