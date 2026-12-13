import Foundation

public enum PathGuard {
    public static func resolvedPath(_ url: URL) -> String {
        resolve(url.standardizedFileURL, depth: 0).standardizedFileURL.path
    }

    public static func isInside(_ url: URL, root: URL) -> Bool {
        let base = resolvedPath(root)
        let target = resolvedPath(url)
        return target == base || target.hasPrefix(base + "/")
    }

    private static func resolve(_ url: URL, depth: Int) -> URL {
        var tail: [String] = []
        var probe = url
        let fm = FileManager.default
        while (try? fm.attributesOfItem(atPath: probe.path)) == nil && !fm.fileExists(atPath: probe.path) {
            let parent = probe.deletingLastPathComponent()
            if parent.path == probe.path { break }
            tail.append(probe.lastPathComponent)
            probe = parent
        }
        var resolved = probe.resolvingSymlinksInPath().standardizedFileURL
        if depth < 16, let dest = try? fm.destinationOfSymbolicLink(atPath: resolved.path) {
            let next =
                dest.hasPrefix("/")
                ? URL(fileURLWithPath: dest)
                : resolved.deletingLastPathComponent().appendingPathComponent(dest)
            resolved = resolve(next.standardizedFileURL, depth: depth + 1)
        }
        for component in tail.reversed() {
            resolved.appendPathComponent(component)
        }
        return resolved
    }
}
