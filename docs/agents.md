# Chat in the editor

Open **Chat** in the top bar or press **⌥⌘A**. Enable built-in chat under **Settings → Chat & AI** if needed.
Click a suggestion to start a draft. Use **+** to attach files or the current frame and to choose image or 3D models.
Choose **Options** beside **Send** to set how often the agent pauses and to review permissions.

Chat follows new replies while you’re at the bottom. Scroll up to read earlier messages without losing your place.
Scroll back to the bottom or click the down arrow (**⌘↓**) to follow replies again.

Select a passage in a reply, type a comment and click **Add**. Select more passages or use the speech
bubble on a selected layer. Click an attachment to edit it or use × to remove it. Send once to share all
the remaining excerpts and comments as text with the selected model.

Ask the assistant to remember a project preference or enter it in **Project notes**. Notes travel with
the project and are shared with each chat provider. Keep secrets out of them. The
[beta review plan](beta-review.md) covers provider switches, continuity and feedback.

Click the project tools icon in the Chat header to check the local project tools and see the last reply status.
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

For a new aspect ratio, a copy change or a revised chart, see [delivery checks for short 2D scenes](layout-checks.md).
These tools can measure every export frame and preview a refit before saving it.

Review chat edits under **Activity**. Chat can restore existing scenes when the checkpoint, history and
ending revisions agree. It leaves project settings, media files and thumbnails alone. Changes to scene
membership or conflicting edits block restoration. If a write fails after other scenes were restored, the
editor reports the partial result and keeps the conversation.

When you ask for a starting point, the chat can offer two or three **Worlds**. Choose **Preview world**
to hear a short motif with the proposed frames. Pick a direction or describe what to keep from each one.
Later checkpoints cover **looks**, a **storyboard** and the **motion feel**. Each look shows the same key moment at the level of finish your brief calls for.
The agent explores decisions that are still open and keeps approved elements consistent. For example, with a
palette already chosen, you might compare different compositions. Use **View large** to compare the options
and comment on individual storyboard frames. Drafts stay out of the scene list and exports and remain available
for comparison. Select checkpoints in **Settings → Chat & AI → New chats**, or say “just build it” for one request.
Outside agents get the same steps from `guide("direction")`.

### Let the agent direct a first cut

New chats default to **Make it for me** unless you selected creative approvals in **Settings → Chat & AI → New chats**.
**Step by step** uses those approvals, or all four stages when none are selected. Switch modes under **Options** beside **Send**. A conversation that already has messages keeps its existing workflow. The agent
can still ask for essential missing information. In a new Codex chat, you can allow imports of images
generated in that chat for the first reply. **Audio review** starts off. Choose **Options → Audio review → First reply only**
to allow up to ten excerpts from one scene during the first reply. Each clip can be up to 15 seconds long.

For longer Codex sessions, choose **Options → Audio review → Allow for this chat**, or
**Allow audio for this chat** on the permission card. Codex can then receive repeated excerpts of
up to 15 seconds each from any scene or draft in this project across replies. Audio becomes part
of the conversation. **Revoke** stops new requests from using this permission. Stopping the run or
closing the connection also clears it. Deletion, other file access and paid generation keep their
normal permission checks.

For a new film with sound, the director is prompted to try a short passage with picture and sound
together, check that combination and explain the next change. The chat shows progress as tools
finish. Expand the activity details to inspect calls. A locked picture or a silent brief takes priority.

Ask explicitly for an export if you want a movie file.
Chat keeps both versions of a revised movie in the default exports folder. The clock on Export warns
when the latest recognised scene or project movie predates edits. Custom file names are outside this check.

For an optional second opinion, choose **Codex CLI** and enable **Director’s Eye** under **Settings → Chat & AI → Automatic reviews**.
In **Make it for me**, it reviews the last changed playable scene using frames, the brief and audio measurements.
It can start up to two repairs in the first four minutes of review. A repair already underway can run longer.
The next inspection includes a timestamped sequence around the highest-priority finding.
Files exported before repairs retain the earlier cut. Separate Codex reviews and edits use additional time and quota.
The reviewer sees an audio sheet for cuts up to three minutes. Listening requires a separate audio audition.

For a landing page, paste a public HTTPS link in your request. The `read_page` tool asks before downloading
that address and sending static text and inline design hints to the model. It does not run scripts, sign in or follow redirects.
Use the final address or supply a screenshot for pages that require JavaScript.
The `review_cut` tool samples the edit in order, flags recurring effects and reports the latest audition.
It cannot hear audio. Models with audio input can request a separate `audio_listen` review of the assembled mix.

For a tutorial or product film, `editor_frame` saves the viewer and timeline of a saved scene as a
PNG in project assets. To play or scrub through the edit, give it an MP4 name, the first and last
scene times in `time` and `end_time`, and a `duration` of 0.1 to 4 seconds. The result is a silent
30 fps clip. Set the last time earlier than the first to rewind. The tool renders a temporary copy
of just the selected scene, including a draft, with up to 512 MiB of referenced media. It never captures the desktop or chat. Layer and sound names appear on the timeline.
Check them before sharing. Capture again after revising a scene to show the new version.

### Carry a look across episodes

1. In a finished project, pause on a frame that shows the look you want. A title frame is useful for a recurring show.
2. Open **Chat → … → Visual style… → Save as style…**. Name the series. You can note what should stay consistent, such as a slow camera or restrained cuts. The preview shows the frame being saved. Include the existing project guide only if its notes and images belong in future episodes.
3. Choose **Series style** when creating the next project. For an existing project, use **Visual style → Library**. Applying a style can change layers that use theme tokens. Independent artwork stays as drawn.
4. Describe the new episode. The agent can inspect the reference and use its type settings. Check the result, especially with a different canvas or missing fonts. A reference guides the model and cannot guarantee an exact match.

Arclight saves the style locally. It copies the theme and selected references into each new project. The frame includes anything visible on the canvas, including text. Eligible text layers also supply font names, sizes, tracking and colours. Font files, timelines, chat history and audio are excluded. Your connected model may receive the reference when you work with it. Leave **Series style** at **None** for an unrelated project.

## Experimental Claude Code chat

This option is off by default. To use your own Claude Code installation, turn
the option on with `defaults write com.xndrpr.arclight experimental.cliChat -bool true` (or
`ARCLIGHT_EXPERIMENTAL_CLI_CHAT=1`), then choose **Claude CLI** under **Settings → Chat & AI → Provider → CLI apps**. It uses that install's
login, is unsupported, and is meant for your own use only.

## Connect an AI agent

In **Chat → Activity**, choose **Connect an agent**. You can also open **Settings → External agents**.
Choose your app, copy its command or configuration, then copy the project path to give to your agent.

### Start before the script

Ask the connected agent to make a video with Arclight and describe what you want the audience to see or feel. You can start with a brief alone. At connection time Arclight gives the agent guidance for the story, picture and sound. The first project summary repeats it for a blank film. As the first scene takes shape, Arclight suggests checking a short passage with motion and sound together.

Some hosts connect only after drafting a script or omit server instructions. **Copy film prompt** is an optional shortcut for those cases. It includes the open project’s path when available. **Copy project path** gives just the path for a targeted edit.

In a saved or delegated workflow, put this step before the outline so the writer has it too.

> Use Arclight from the first idea. Call `guide` with `{"topic":"story,world"}` before writing the script. Tell me what the audience expects, what changes and how picture and sound reveal it. Pass those beats and timings to everyone making the cut. Keep the choices I’ve approved.

The guide works without opening a project or calling a model. With the CLI, run `arclight prompts story,world`. From the repository, read [Story](../Prompts/Practice/Skills/story.md) and [World](../Prompts/Practice/Skills/world.md). Follow with `art_direction` for a direct build, `direction` for staged approvals and `sound,scoring` for music. For a script alone, stop at the script.

Reconnect after updating the app so clients can refresh their tool descriptions. A saved recipe that first contacts Arclight at export needs this step moved up to the writer. An export request alone leaves the story intact.

### Configure the connection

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
