# Chat in the editor

Enable chat in **Settings → Appearance** and open **AI Chat** at the bottom of the left sidebar with **⌥⌘A**.
Select a passage in a reply, type a comment and click **Add**. Select more passages or use the speech
bubble on a selected layer. Click an attachment to edit it or use × to remove it. Send once to share all
the remaining excerpts and comments as text with the selected model.

Ask the assistant to remember a project preference or enter it in **Project notes**. Notes travel with
the project and are shared with each chat provider. Keep secrets out of them. The
[beta review plan](beta-review.md) covers provider switches, continuity and feedback.

Click **MCP** in the chat header to check the local project tools and see the last reply status.
A local check does not contact the model. The neighboring usage control separates context occupancy
from cumulative processing, including repeated cached input. For Codex, Arclight reads usage and tool
counts from the matching local session when available. It does not send that log to the provider.
**Ask Codex to compact at 80%** requests earlier compaction on later turns when the window size is known.
Codex decides when to summarize.

## Connections

Choose a provider in **Settings ▸ Chat & AI**. Review [what an agent can access](../SECURITY.md#sharing-and-agent-permissions) before connecting.

- **OpenAI API and OpenRouter** use their own keys. Save a key in Settings or use `OPENAI_API_KEY` or `OPENROUTER_API_KEY`. Environment variables take priority.
- **Ollama, LM Studio and llama.cpp** connect to a running local server. **Custom OpenAI-compatible** accepts an HTTPS base URL or loopback HTTP. The server must implement streaming Chat Completions. Select **Browse** to fetch models or enter an exact ID. Choose a model that supports tools for edits and vision for image previews. The server receives the conversation and project context when you send a message.
- **Anthropic API** stores your key in Keychain. Choose a model and effort. Usage is billed to your API account.
- **Vercel AI Gateway** uses `AI_GATEWAY_API_KEY` from Keychain, the environment or `~/.hermes/.env`. Requests go through `ai-gateway.vercel.sh`.
- **OpenAI Codex CLI** uses your local Codex login and Arclight tools. Model choices come from `~/.codex/config.toml` and `models_cache.json`.
- **Antigravity, OpenCode and Gemini CLI** use local ACP connections. Install and sign in to the CLI first.
- **Hermes Agent** uses the providers and credentials configured in your local Hermes installation. Chat asks before Hermes runs a shell command or writes a file with its own tools.

Switching connections can send a summary of earlier messages to the new provider on your next turn.

## Review and recovery

Review chat edits under **Activity**. Chat can restore existing scenes when the checkpoint, history and
ending revisions agree. It leaves project settings, media files and thumbnails alone. Changes to scene
membership or conflicting edits block restoration. If a write fails after other scenes were restored, the
editor reports the partial result and keeps the conversation.

Before building a new scene, the chat can ask you to review a short **brief**, a few **looks**, a **storyboard**
and the **motion feel**. Each look shows the same key moment at the level of finish your brief calls for.
The agent explores decisions that are still open and keeps approved elements consistent. For example, with a
palette already chosen, you might compare different compositions. Use **View large** to compare the options
and comment on individual storyboard frames. Drafts stay out of the scene list and exports and are deleted
after the build. Choose which steps you want under **Settings ▸ Chat & AI ▸
Ask first**, or say "just build it". Outside agents get the same steps from `guide("direction")`.

## Experimental Claude Code chat

This option is off by default. To use your own Claude Code installation, turn
the option on with `defaults write com.xndrpr.arclight experimental.cliChat -bool true` (or
`ARCLIGHT_EXPERIMENTAL_CLI_CHAT=1`), then choose it in **Settings ▸ Chat & AI ▸ Experimental**. It uses that install's
login, is unsupported, and is meant for your own use only.

## Connect an AI agent

The app bundle contains the `arclight` command line, which also runs the MCP server over stdio. Register
`/Applications/Arclight.app/Contents/MacOS/arclight mcp` under the name `arclight`.

### Claude Code

```bash
claude mcp add -s user arclight -- /Applications/Arclight.app/Contents/MacOS/arclight mcp
```

### Hermes Agent

```bash
hermes mcp add arclight -- /Applications/Arclight.app/Contents/MacOS/arclight mcp
```

### Cursor and VS Code

Add a stdio server in your client. Cursor reads `~/.cursor/mcp.json` or the project's `.cursor/mcp.json`.
For VS Code, use `servers` in `.vscode/mcp.json` and add `"type": "stdio"` inside the Arclight entry.

```json
{
  "mcpServers": {
    "arclight": {
      "command": "/Applications/Arclight.app/Contents/MacOS/arclight",
      "args": ["mcp"]
    }
  }
}
```

### Codex

Run `codex mcp add arclight -- /Applications/Arclight.app/Contents/MacOS/arclight mcp`
or add this entry to `~/.codex/config.toml`.

```toml
[mcp_servers.arclight]
command = "/Applications/Arclight.app/Contents/MacOS/arclight"
args = ["mcp"]
```

### Start a session

Pick your agent in the AI panel, Settings ▸ External agents, or Help ▸ Install & Security
Guide to copy the exact command or config with the right path for your copy of the app.

Start a fresh session. To work on a specific project, pass `--project <path>` after `mcp`.
Try this on a copy of [The Reply](../Examples/reply.arclight).

> Have the far window answer sooner. Move the Reply layer 30 frames earlier, keep its three sounds in sync and leave the camera move alone.

If a scene conflicts with another edit, **Keep as Draft** saves the editor’s version under **Recovery drafts**
in the Scenes sidebar. You can reopen it later. It stays out of all-scenes exports and clean copies until
you select **Include in Scenes**. Keep the original project folder until you have resolved the conflict.
