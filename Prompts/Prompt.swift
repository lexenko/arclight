import Foundation

/// Trusted resources shipped with the editor. Never resolve a path relative to a user's project.
/// The app embeds SwiftPM's resource bundle in Contents/Resources. SwiftPM runs beside its bundle.
public enum Prompt {
    private static let root = Bundle.module.resourceURL!

    // Only template text is scanned. Values may themselves contain braces, markup or other placeholders.
    private static let slot = #/\{\{([A-Za-z][A-Za-z0-9_]*)\}\}/#

    public static func text(_ name: String, _ values: [String: String] = [:]) -> String {
        precondition(
            name.split(separator: "/").allSatisfy {
                !$0.isEmpty && $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
            })
        let url = root.appendingPathComponent(name).appendingPathExtension("md")
        guard let source = try? String(contentsOf: url, encoding: .utf8), !source.isEmpty else {
            preconditionFailure("Missing packaged prompt: \(name)")
        }
        return expand(source.trimmingCharacters(in: .newlines), values)
    }

    static func expand(_ source: String, _ values: [String: String]) -> String {
        var unused = Set(values.keys)
        let result = source.replacing(slot) { match in
            let key = String(match.1)
            guard let value = values[key] else { preconditionFailure("Missing prompt value: \(key)") }
            unused.remove(key)
            return value
        }
        precondition(unused.isEmpty, "Unused prompt values: \(unused)")
        return result
    }
}
