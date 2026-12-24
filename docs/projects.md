# Command line and project files

The same binary is the app, the MCP server and a command-line renderer. From a source checkout, use
`swift run arclight …`. With the app installed, use `/Applications/Arclight.app/Contents/MacOS/arclight …`.

```
arclight [open <project.arclight>]       open the editor
arclight render <project> [--scene ID] [--time S]... [--scale F] [--transparent] [--out FILE.png]
arclight export <project> [--scene ID]... [--format mp4|hevc|prores|png] [--scale F] [--fps N] [--out DIR] [--join]
arclight validate <project>              check every scene against the schema and expressions
arclight check <project>                 every problem project_check finds (fonts, assets, symbols, tokens)
arclight critique <project> [--scene ID] [--strict]
                                         layout, spatial, contrast and motion checks. --strict exits 1 on errors
arclight info <project>                  project and scene summary
arclight new <path.arclight> [--name N]  create an empty project
arclight docs [--out FILE.md]            print the scene format reference
arclight mcp [--project <project>] [--chat]
                                         run the MCP server on stdio
arclight --version
```

The editor keeps existing exports and numbers new copies. CLI and MCP exports and saved renders stop if
the destination exists. Choose a fresh path for each run. Movies include unmuted scene audio, and
`--join` also includes the project soundtrack and audio tails, even for a single scene. Missing or unreadable
required audio stops movie export. PNG sequences are silent and use a separate `<name>_png` folder.

`arclight snapshot` (renders the editor UI off-screen to a PNG) and `arclight clickprobe` (replays clicks into
off-screen views) are development tools. See [CONTRIBUTING.md](../CONTRIBUTING.md).

## Project format

An Arclight project is a folder with the `.arclight` extension. Keep the folder intact when copying it.

```
Launch.arclight/
  project.json          name, canvas size, fps, theme tokens, scene order
  scenes/<id>.json      one scene per file: layers, keyframes, expressions, camera, look, audio
  assets/               images, video and audio
  fonts/                project fonts, registered automatically when the project opens
  symbols/*.json        project symbol packs
  templates/*.json      project templates
  exports/              rendered videos (default output folder)
  .history/             every saved revision of every scene
  .arclight/            the activity log (activity.jsonl) and notes for the agent (notes.json)
  .state.json           what the editor last showed (scene, selection, playhead), for the agent
```

The engine generates the [property reference](scene-format.md) from its schema.

### Sharing a project

Use **File → Export Clean Project** to make a copy without local chats, history, notes or drafts. Review media, metadata and licences before posting it. See [sharing and agent permissions](../SECURITY.md#sharing-and-agent-permissions).
