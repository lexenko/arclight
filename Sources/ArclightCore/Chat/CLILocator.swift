import Foundation

public enum CLILocator {
    public static let name = "claude"
    public static let hermesName = "hermes"
    public static let codexName = "codex"

    static func searchPath(_ existing: String?) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let extra = [
            "\(home)/.opencode/bin", "\(home)/.local/bin", "\(home)/.claude/local", "\(home)/.npm-global/bin",
            "\(home)/.bun/bin", "\(home)/.volta/bin", "/opt/homebrew/bin", "/usr/local/bin",
        ]
        return (extra + (existing ?? "/usr/bin:/bin").split(separator: ":").map(String.init)).joined(separator: ":")
    }

    public static func locate(custom: String) -> URL? { locate(name: name, custom: custom) }

    public static func locateHermes(custom: String) -> URL? { locate(name: hermesName, custom: custom) }

    public static func locateCodex(custom: String) -> URL? { locate(name: codexName, custom: custom) }

    public static func locate(name: String, custom: String) -> URL? {
        let fm = FileManager.default
        let c = (custom as NSString).expandingTildeInPath
        if !c.isEmpty { return fm.isExecutableFile(atPath: c) ? URL(fileURLWithPath: c) : nil }
        for dir in searchPath(nil).split(separator: ":") {
            let p = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: p) { return URL(fileURLWithPath: p) }
        }
        let out = run(URL(fileURLWithPath: "/bin/zsh"), ["-lc", "command -v \(name)"])
        return out.flatMap { fm.isExecutableFile(atPath: $0) ? URL(fileURLWithPath: $0) : nil }
    }

    public static func version(_ exe: URL) -> String? { run(exe, ["--version"]) }

    public static func hermesVersion(_ exe: URL) -> String? {
        if let v = run(exe, ["acp", "--version"]) { return "v\(v)" }
        return run(exe, ["--version"], firstLine: true)
    }

    public static func codexVersion(_ exe: URL) -> String? { run(exe, ["--version"], firstLine: true) }

    static func environment(including executable: URL? = nil) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let bin = executable?.deletingLastPathComponent().path ?? ""
        let path = searchPath(env["PATH"])
        env["PATH"] = bin.isEmpty ? path : "\(bin):\(path)"
        return env
    }

    private static func run(_ exe: URL, _ args: [String], firstLine: Bool = false) -> String? {
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        p.environment = environment(including: exe)
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let s = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard p.terminationStatus == 0 && !s.isEmpty else { return nil }
        let lines = s.split(separator: "\n")
        return (firstLine ? lines.first : lines.last).map(String.init)
    }
}
