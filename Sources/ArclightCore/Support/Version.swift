import Foundation

public enum ArclightVersion {
    // Release builds take their version from the tag via bundle.sh. SwiftPM has no app Info.plist.
    struct Build {
        let release: String
        let preview: String?

        init(info: [String: Any]) {
            release = info["ArclightRelease"] as? String ?? "0.3.0-beta.1"
            let label = info["ArclightPreview"] as? String
            preview = label?.isEmpty == false ? label : nil
        }

        var number: String { String(release.prefix { $0 != "-" }) }
        var stage: String {
            if preview != nil { return "preview" }
            return release.split(separator: "-", maxSplits: 1).dropFirst().first.map(String.init) ?? "release"
        }
        var display: String {
            if let preview { return "\(number) (preview · \(preview))" }
            return number == release ? number : "\(number) (\(stage))"
        }
    }

    private static let build = Build(info: Bundle.main.infoDictionary ?? [:])
    public static let number = build.number
    public static let stage = build.stage
    public static let release = build.release
    public static let preview = build.preview
    public static let display = build.display
}
