import ArclightPrompts
import Foundation

extension CodexChatBackend {
    static func tomlString(_ s: String) -> String {
        var out = "\""
        for ch in s {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: out.append(ch)
            }
        }
        out += "\""
        return out
    }

    public static func editorArguments(projectPath: String) -> [String] {
        ["mcp", "--project", projectPath, "--chat", "--native-image-gen"]
    }

    func arguments(resume: String?, images: [String] = [], approveMCP: Bool = true) -> [String] {
        var editor = Self.editorArguments(projectPath: projectPath)
        let selected = model.isEmpty ? catalog.current : model
        if let selected, catalog.models.first(where: { $0.id == selected })?.inputModalities?.contains("audio") == true
        {
            editor.append("--audio-input")
        }
        let mcpArgs = editor.map(Self.tomlString)
            .joined(separator: ",")
        var a = ["exec", "--json", "--skip-git-repo-check"]
        a += EditorToolIsolation.codexArguments()
        a += [
            "-c", "sandbox_mode=\"read-only\"",
            "-c", "model_reasoning_effort=\(Self.tomlString(effort.rawValue))",
            "-c", "mcp_servers.arclight.command=\(Self.tomlString(serverCommand))",
            "-c", "mcp_servers.arclight.args=[\(mcpArgs)]",
            "-c", "mcp_servers.arclight.enabled=true",
            "-c", "mcp_servers.arclight.required=true",
            "-c", "mcp_servers.arclight.env_vars=[\"ARCLIGHT_AUDIO_AUTHOR\"]",
        ]
        if let window = earlyCompactionWindow, (32000...100000000).contains(window) {
            a += ["-c", "model_auto_compact_token_limit=\(window * 4 / 5)"]
        }
        if approveMCP {
            a += ["-c", "mcp_servers.arclight.default_tools_approval_mode=\"approve\""]
        }
        if !model.isEmpty {
            a += ["--model", model]
        }
        let imageArgs = images.flatMap { ["--image", $0] }
        if let resume {
            a += ["resume"] + imageArgs + [resume, "-"]
        } else {
            a += imageArgs + ["-"]
        }
        return a
    }

    public static func systemPrompt(projectPath: String) -> String {
        let instructions = Prompt.text("Runtime/Providers/codex") + "\n" + EditorToolIsolation.codexInstructions
        return ChatPrompt.system(instructions: instructions, projectPath: projectPath)
    }

    static func promptText(
        _ text: String, attachments: [ChatAttachment], context: String?, systemPrompt: String?
    ) -> (prompt: String, images: [String]) {
        var parts: [String] = []
        if let systemPrompt, !systemPrompt.isEmpty {
            parts.append("<arclight_instructions>\n\(systemPrompt)\n</arclight_instructions>")
        }
        if let context, !context.isEmpty {
            parts.append(context)
        }
        var images: [String] = []
        var notes: [String] = []
        for a in attachments {
            var note = "- \(a.name): \(a.path)"
            switch a.kind {
            case .image:
                if FileManager.default.isReadableFile(atPath: a.path) {
                    images.append(a.path)
                } else {
                    note += " (couldn't be read as an image)"
                }
            case .text:
                if let d = try? Data(contentsOf: URL(fileURLWithPath: a.path)) {
                    var s = String(decoding: d, as: UTF8.self)
                    if s.count > ChatAttachment.maxTextChars {
                        s = String(s.prefix(ChatAttachment.maxTextChars)) + "\n… (cut here)"
                    }
                    parts.append("<file name=\"\(a.name)\">\n\(s)\n</file>")
                }
            case .pdf:
                parts.append("[Attached PDF file at \(a.path)]")
            case .file:
                note += " (not readable in the chat; import it to use it)"
            }
            notes.append(note)
        }
        if !notes.isEmpty {
            let header = Prompt.text(
                "Runtime/Orchestration/attachments", ["files": attachments.count == 1 ? "this file" : "these files"])
            parts.append(([header] + notes).joined(separator: "\n"))
        }
        if !text.isEmpty || parts.isEmpty {
            parts.append(text)
        }
        return (parts.joined(separator: "\n\n"), images)
    }

    func reviewArguments(images: [String]) -> [String] {
        var args = [
            "exec", "--json", "--ephemeral", "--ignore-user-config", "--skip-git-repo-check",
            "--sandbox", "read-only", "--output-schema", "response.json", "--output-last-message", "result.json",
        ]
        for feature in EditorToolIsolation.codexDisabledFeatures + ["image_generation"] {
            args += ["--disable", feature]
        }
        for override in EditorToolIsolation.codexConfigOverrides { args += ["-c", override] }
        args += ["-c", "model_reasoning_effort=\"medium\""]
        if !model.isEmpty { args += ["--model", model] }
        return args + images.flatMap { ["--image", $0] } + ["-"]
    }
}
