import Foundation

enum EditorToolIsolation {
    static let codexDisabledFeatures = [
        "shell_tool",
        "plugins",
        "apps",
        "hooks",
        "browser_use",
        "computer_use",
        "memories",
        "tool_suggest",
        "multi_agent",
        "multi_agent_v2",
    ]

    static let codexConfigOverrides = [
        "agents.enabled=false",
        "web_search=\"disabled\"",
        "skills.include_instructions=false",
        "project_doc_max_bytes=0",
    ]

    static func codexArguments() -> [String] {
        var args: [String] = []
        for feature in codexDisabledFeatures {
            args += ["--disable", feature]
        }
        args += ["--enable", "image_generation"]
        for override in codexConfigOverrides {
            args += ["-c", override]
        }
        return args
    }

    static let codexInstructions = """
        Editor-only tools: use only Arclight MCP tools plus Codex's built-in image_gen. Do not use shell or terminal, \
        filesystem exploration, skills, plugins, apps, web search, memories, subagents, or other host tools. Never \
        inspect user config, credentials, or secrets. If Arclight MCP is unavailable, stop and report the blocker \
        instead of falling back to host tools.
        """

    static let hermesInstructions = """
        Editor-only tools: use only Arclight MCP tools and native image generation where available. Do not call \
        session_search, skills, plugins, memory, cronjob, delegation, code execution, browser or computer tools, \
        terminal/shell, or general filesystem tools. Never inspect user config, credentials, or secrets or unrelated \
        sessions. If Arclight MCP is unavailable, stop and report the blocker instead of falling back to host tools.
        """

    static let hermesReminder =
        "Editor-only tools: use Arclight MCP (and native image_gen where available) only. No session_search, skills/plugins, terminal/shell, or reading config/secrets. Stop if Arclight MCP is unavailable."

    private static let hermesPolicyEnvironmentKeys = [
        "HERMES_YOLO_MODE",
        "HERMES_YOLO",
        "HERMES_SAFE_MODE",
        "HERMES_IGNORE_USER_CONFIG",
        "HERMES_IGNORE_RULES",
        "HERMES_ACCEPT_HOOKS",
        "HERMES_ENABLE_PROJECT_PLUGINS",
        "HERMES_ACP_AUTO_APPROVE",
    ]

    static func hermesEnvironment(_ env: [String: String]) -> [String: String] {
        var clean = env
        for key in hermesPolicyEnvironmentKeys {
            clean.removeValue(forKey: key)
        }
        return clean
    }

    private static let blockedHermesTools: Set<String> = [
        "session_search",
        "chat_history_lookup",
        "skills_list",
        "skill_view",
        "skill_manage",
        "delegate_task",
        "execute_code",
        "browser_exec",
        "browser_cdp",
        "browser_dialog",
        "browser_vault",
        "cronjob_manage",
        "manage_connections",
        "computer_use",
        "memory",
    ]

    private static let safeHermesReadTools: Set<String> = [
        "read_file",
        "search_files",
        "vision_analyze",
    ]

    static func blockedHermesTool(title: String) -> String? {
        let name = HermesUpdateParser.toolName(from: title).lowercased()
        if blockedHermesTools.contains(name) || name.hasPrefix("kanban_") || name.hasPrefix("skill_")
            || name.hasPrefix("skills_")
        {
            return "Blocked \(name): unrelated host tool is disabled in Arclight editor chat."
        }
        return nil
    }

    static func allowsHermesReadTool(_ title: String) -> Bool {
        let name = HermesUpdateParser.toolName(from: title).lowercased()
        return safeHermesReadTools.contains(name)
    }
}
