import ArclightCore
import Foundation

extension MCPServer {
    func scriptTools() -> [Tool] {
        [
            Tool(
                name: "project_decision",
                description:
                    "Read project notes, or append one explicit lasting user preference with remember. Never store guesses, transcript content or credentials. Style belongs in style_set.",
                schema: schema(["remember": prop("string", "User-approved project rule, at most 240 characters")])
            ) { [unowned self] args in
                let project = try requireStore().url
                guard let rule = args["remember"]?.string else {
                    return text(ProjectNotes.read(project) ?? "No project notes")
                }
                let existing = try ProjectNotes.load(project)
                let clean = rule.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
                guard !clean.isEmpty, clean.count <= 240 else {
                    throw ToolError("Use one short rule of 1–240 characters")
                }
                let line = "- " + clean
                if existing.components(separatedBy: .newlines).contains(line) { return text("Already remembered") }
                let next = existing.isEmpty ? line : existing + "\n" + line
                guard next.count <= ProjectNotes.maxLength else {
                    throw ToolError("Project notes full. Ask the user to review them.")
                }
                try ProjectNotes.write(next, project: project)
                return text("Remembered in Project notes")
            },
            Tool(
                name: "script_get", description: "Read project script by character offset, up to 12000 characters.",
                schema: schema(["offset": prop("integer"), "limit": prop("integer")]), readOnly: true
            ) { [unowned self] a in
                let s = try requireStore()
                let offset = try SafeNumber.int(a["offset"]?.double ?? 0, "offset", in: 0...2_000_000)
                let limit = try SafeNumber.int(a["limit"]?.double ?? 4000, "limit", in: 1...12000)
                guard let script = ProjectScript.read(s.url), !script.isEmpty else { return text("No project script") }
                return text("offset \(offset) of \(script.count)\n" + script.dropFirst(offset).prefix(limit))
            },
            Tool(
                name: "script_set", description: "Replace the project script only on user request.",
                schema: schema(["text": prop("string")], required: ["text"])
            ) { [unowned self] a in
                let s = try requireStore()
                try ProjectScript.save(try a.str("text"), project: s.url)
                return text("Project script saved")
            },
            Tool(
                name: "script_import", description: "Replace script with a project-relative UTF-8 md/txt/srt/vtt file.",
                schema: schema(["path": prop("string")], required: ["path"])
            ) { [unowned self] a in
                let s = try requireStore()
                let source = s.url.appendingPathComponent(try a.str("path")).resolvingSymlinksInPath()
                guard PathGuard.isInside(source, root: s.url),
                    ProjectScript.extensions.contains(source.pathExtension.lowercased()),
                    try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
                else { throw ToolError("Choose a script file inside this project") }
                try ProjectScript.save(ProjectScript.load(source), project: s.url)
                return text("Project script imported")
            },
        ]
    }
}
