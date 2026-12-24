import Foundation

extension PublicPage {
    // Only report evidence from the approved response. No subrequests, layout
    // guesses or executing third-party markup in a web view.
    static func appearance(_ source: String) -> String {
        let html = source.replacingOccurrences(
            of: #"(?is)<!--.*?-->|<(script|template|noscript)\b[^>]*>.*?</\1\s*>"#, with: " ",
            options: .regularExpression)
        var patterns: [String: NSRegularExpression] = [:]
        func matches(_ pattern: String, in string: String, _ visit: (String) -> Void) {
            guard
                let regex = patterns[pattern] ?? (try? NSRegularExpression(pattern: pattern, options: .caseInsensitive))
            else { return }
            patterns[pattern] = regex
            regex.enumerateMatches(in: string, range: NSRange(string.startIndex..., in: string)) { match, _, _ in
                if let match, let range = Range(match.range(at: 1), in: string) { visit(String(string[range])) }
            }
        }
        var paints: [String: Int] = [:], shapes: [String: Int] = [:]
        var fonts: [String] = [], themes: [String] = [], tiles: [String] = []
        func addFont(_ name: String) {
            let name = name.trimmingCharacters(in: .whitespaces)
            if fonts.count < 6 && !name.isEmpty && !fonts.contains(name) { fonts.append(name) }
        }
        func pigments(_ markup: String) {
            matches(#"(#[a-f0-9]{6}|#[a-f0-9]{8}|#[a-f0-9]{3,4})\b"#, in: markup) {
                paints[$0.uppercased(), default: 0] += 1
            }
        }
        func style(_ css: String) {
            pigments(css)
            matches(#"font-family\s*:\s*['"]?([a-z0-9 _-]{1,48})"#, in: css, addFont)
        }
        matches(#"(?s)<style\b[^>]*>(.*?)</style\s*>"#, in: html, style)
        matches(#"(<[a-z][^<>]{0,8192}>)"#, in: html) { tag in
            let name = String(tag.dropFirst().prefix(while: \.isLetter)).lowercased()
            switch name {
            case "rect", "path", "circle", "line", "polygon", "ellipse": shapes[name, default: 0] += 1
            case "meta" where tag.lowercased().contains("theme-color"):
                matches(#"content\s*=\s*['"](#[a-f0-9]{3,8})['"]"#, in: tag) {
                    if themes.count < 2 { themes.append($0.uppercased()) }
                }
            case "link":
                matches(#"[/\"']([a-z0-9_-]{1,48})\.(?:woff2?|otf|ttf)\b"#, in: tag, addFont)
            case "pattern" where tiles.count < 4:
                var dims: [String] = []
                for dimension in ["width", "height"] {
                    matches(dimension + #"\s*=\s*['"]([0-9.]{1,8})['"]"#, in: tag) { dims.append($0) }
                }
                if dims.count == 2 { tiles.append(dims.joined(separator: "×")) }
            default: break
            }
            if tag.contains("#") || tag.contains("style") {
                matches(#"(?:\s(?:fill|stroke|stop-color|style))\s*=\s*(\"[^\"]*\"|'[^']*')"#, in: tag, style)
            }
        }
        func ranked(_ counts: [String: Int]) -> String {
            counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
                .prefix(10).map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")
        }
        var lines: [String] = []
        if !themes.isEmpty { lines.append("Theme " + themes.joined(separator: ", ")) }
        if !paints.isEmpty { lines.append("Inline paints " + ranked(paints)) }
        if !fonts.isEmpty { lines.append("Font hints " + fonts.joined(separator: ", ")) }
        if !shapes.isEmpty { lines.append("SVG marks " + ranked(shapes)) }
        if !tiles.isEmpty { lines.append("Repeating tiles " + tiles.joined(separator: ", ")) }
        return lines.joined(separator: " · ")
    }
}
