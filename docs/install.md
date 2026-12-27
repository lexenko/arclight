# Installing Arclight

Arclight 0.3.0 RC 1 is a prerelease for Apple Silicon Macs running macOS 14 or later.
Keep a copy of important projects before trying the release candidate. [Arclight 0.2.1](https://github.com/lexenko/arclight/releases/tag/v0.2.1) is the stable release.

**The release is ad-hoc signed and not notarized.** Arclight isn't signed with a paid Apple Developer ID yet, so
macOS's protection (Gatekeeper) can't check who made it and warns the first time you open a downloaded copy. Check the source and integrity of the download before opening it.

## Download the release

1. From the [0.3.0 RC 1 release](https://github.com/lexenko/arclight/releases/tag/v0.3.0-rc.1), download `Arclight-0.3.0-rc.1.zip` and its matching `.sha256` file into the same folder.
2. In that folder, run the following command.

   ```bash
   shasum -a 256 -c Arclight-0.3.0-rc.1.zip.sha256
   ```

   Continue only if the named ZIP reports `OK`. This checks that the bytes match the release. It does not verify the developer’s identity.
3. Quit any running copy of Arclight. Unzip the archive and move `Arclight.app` to `/Applications`. To keep the stable app, give the release candidate a different name before moving it. Open the app once.
4. If macOS cannot verify the developer and you trust this release, use **System Settings ▸ Privacy & Security ▸ Open Anyway** and confirm.

If macOS reports damage or malware, stop. Discard that copy and check the release source. See [Apple’s guide to opening apps safely](https://support.apple.com/en-us/102445).

## Build and install it yourself

Install full Xcode for the SwiftUI macros. If your active toolchain is the standalone Command Line Tools, set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in your shell before building.

```bash
git clone --branch v0.3.0-rc.1 https://github.com/lexenko/arclight.git && cd arclight
Scripts/install.sh
```

The script builds the app (`Scripts/bundle.sh`), copies it to `/Applications`, clears the quarantine flag, signs it
ad-hoc for your Mac and registers it with Launch Services, so it shows up in Launchpad and Spotlight. Apps you build
yourself aren't quarantined, so macOS doesn't warn. To install somewhere else: `DEST=~/Applications Scripts/install.sh`.

For a later release, fetch the tags and check out the desired version before running `Scripts/install.sh` again. Quit Arclight first. The script stops if it's running.

## If the app disappears or "quits unexpectedly" after an update

- **Don't copy a new build on top of a running app.** macOS caches the old signature and kills the new one. Quit
  Arclight, then run `Scripts/install.sh`, which replaces the app cleanly.
- **Don't run Arclight from the `dist/` folder.** `Scripts/bundle.sh` deletes and rebuilds `dist/Arclight.app` every
  time. Install it to `/Applications` and run it from there.
- If security software quarantines the app, review its alert before reinstalling.

The same troubleshooting steps are in the app under **Help ▸ Install & Security Guide…**.

## Connect an AI agent

The `arclight` executable inside the app bundle is also the MCP server. Register it once, under the name `arclight`,
pointing at the installed copy (not a build folder, which may be deleted):

```bash
claude mcp add -s user arclight -- /Applications/Arclight.app/Contents/MacOS/arclight mcp
```

That's for Claude Code. Other MCP clients (Codex, Hermes, Cursor, VS Code and others) run the same command over stdio: command
`/Applications/Arclight.app/Contents/MacOS/arclight`, arguments `["mcp"]`. The [agent guide](agents.md#connect-an-ai-agent)
has the configuration for each, and you can pick your agent/harness directly in the editor's AI panel, Settings ▸ External agents, or **Help ▸ Install & Security Guide…** to copy the exact command or config with the right path. If you move the app, register it again with the new path.

## Where Arclight keeps its files

Projects are folders wherever you save them (new ones default to `~/Movies/Arclight`). Outside projects, Arclight uses:

| Path | What |
|---|---|
| `~/Library/Application Support/Arclight/library/` | Your templates, theme presets and symbol packs (`templates/`, `themes/`, `symbols/`) |
| `~/Library/Application Support/Arclight/agents/`, `editors/` | Small presence files: which agent sessions and editor windows are running, and on which projects |
| `~/Library/Logs/Arclight/` | `clicks.log`, written only while **Help ▸ Record Click Diagnostics** is on |
| `~/Library/Caches/Arclight/thumbs/` | Thumbnails for the project list; safe to delete |
| Settings domain `com.xndrpr.arclight` | App preferences (`defaults read com.xndrpr.arclight`) |

To remove Arclight completely, delete the app and these folders, and run `defaults delete com.xndrpr.arclight`.

## For maintainers: signed and notarized releases (planned)

Releases are currently ad-hoc signed. The plan is to sign them with an Apple **Developer ID** (Apple Developer
Program membership) and **notarize** them, which removes every warning for everyone who downloads the app.
`Scripts/bundle.sh` already supports this:

```bash
# once: store notary credentials in the keychain
xcrun notarytool store-credentials arclight-notary --apple-id <apple-id> --team-id <TEAMID>

# each release
DEVELOPER_ID="Developer ID Application: <Name> (<TEAMID>)" NOTARY_PROFILE=arclight-notary Scripts/bundle.sh
ditto -c -k --keepParent dist/Arclight.app dist/Arclight.zip
```

With `DEVELOPER_ID` set, `bundle.sh` signs with the hardened runtime and a secure timestamp; with `NOTARY_PROFILE`
as well, it submits the app to Apple's notary service, waits for the result and staples the ticket to the app.
Without either, it signs ad hoc.

Build and verify the ZIP on a Mac. Upload the ZIP and its SHA-256 checksum manually when creating the GitHub release.
Pushing a tag alone does not build or publish the app.

## Getting started with 0.3.0 RC 1

1. Choose the tools you want in **Help → Quick Start Tutorial** or **Settings → Appearance**. Motion editing and export work without AI. Built-in chat, external agent activity, scripts and thumbnails are independent options. Hiding external activity leaves separately configured MCP clients connected.
2. Create a project. **Set style** lets you describe the look or add a reference image. The Library tab contains starting points and saved styles. Details includes colors and fonts.
3. If you use **Script**, paste narration or import a UTF-8 MD, TXT, SRT or VTT file up to 2 MB. Use **Insert scene heading** before a section to link it to a scene by name.
4. For built-in chat, sign in to your preferred CLI or add an API key in **Settings → Chat & AI**. Use **Add note** on selected layers or right-click a message and choose **Quote in reply**. You can combine several notes in one message.
5. Under **Settings → Project → Languages**, add a language and supply translations or replacement images. Matching source text and images share replacements throughout the project. Choose Original to return to the source. The active language applies to preview and export.
6. Open **Keyboard shortcuts** with ⌘? and search by action or key. In Motion, ⌘0 fits the canvas. For scene settings, deselect layers and use the inspector.

The project stores the script and chat locally. Your selected provider receives project context, which can include script excerpts, layer values, style references and a summary of previous messages after switching. Review sensitive material before changing providers or sharing project bundles.

Use [GitHub Issues](https://github.com/xndrpr/arclight/issues/new/choose) for bugs and ideas or [email feedback](mailto:axndrpr@gmail.com). Remove credentials and private project data before attaching files.
