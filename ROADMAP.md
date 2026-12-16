# Arclight roadmap

The goal is to make one project useful from the first sketch to the published video. Imagine cutting an interview, animating a statistic over the footage, then reusing its illustration and type on a thumbnail. You could ask an AI assistant to draft any of those edits and finish them by hand.

This is a proposal. The order reflects what we want to learn first. There are no promised release dates.

## Available in the beta

- **Motion** gives you a timeline, keyframes, sound, 2D and 3D layers, and video export.
- **Thumbnails (Preview)** is an early workspace for covers and still images. Enable it in Quick Start or **Settings → Appearance**, then press **⌘2**. Tools and layout may change as we learn from feedback.
- Both workflows support manual editing. You can opt into AI chat or connect an external agent over MCP.

## Current focus on sound design

We’re working on how an AI assistant makes sound choices with you. A useful first question is “What should we hear?” You might already have the narration and music, need a full soundscape, or want just one carefully timed effect.

Our next test is a narrated sequence with several cuts. Can you keep the voice clear, let the ambience run through a cut and change one cue without disturbing the rest of the mix? We want feedback on where the assistant adds too much, misses a beat or should leave silence.

[Try a sound design exercise](docs/sound-design.md) using the Alpes project.

## Next up for feedback

### Choose your workspace at startup

Start with the two existing workspaces. On first launch, choose Motion, Thumbnails or both. Pick a default and decide whether to show the AI panel. Skip setup to keep today's layout. Change any choice later in Settings.

A useful first test is opening a motion project on a Mac set up for thumbnails. Arclight should offer to show Motion for that project, preserve every layer and leave the startup preference alone. Hiding a workspace should never discard data or change an agent's permissions.

### Reuse artwork across formats

Try turning a title card into a thumbnail. Bring over editable text, shapes, images and theme colours. Let the creator choose whether later changes follow the original or stay independent. Make that choice visible before an AI edit affects more than one output.

## Longer-term experiments

| Workspace | First useful task | What would make it work |
| --- | --- | --- |
| Illustration | Draw a reusable vector icon, then animate it in Motion | Editable paths, handles, fills and strokes that survive the round trip |
| Video | Trim two clips, add a motion title and export a short cut | Frame-accurate cuts, synced audio and a preview that matches export |

For either experiment, the AI should propose edits you can inspect, adjust and undo. The same task should be possible with the mouse and keyboard.

## Help set priorities

[Open an issue](https://github.com/xndrpr/arclight/issues) describing one recent project. What did you start with, where did you have to switch apps, and what did you need to deliver? Include which tools you would show on first launch. Please use synthetic examples or remove private media and chat history.

See the [contributor guide](CONTRIBUTING.md) before starting a large change.
