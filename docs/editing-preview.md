# Editing a film with sound

Local previews from 0.2.0-beta.4 include project playback, video import and linked effects. Beta.5 adds sound direction, audio scrubbing and a bounded picture cache.

## Watch the cut

Click **Project** at the left of the scene transport. The overview starts at your current frame. Use Home to play from the first shot. Click or drag on the strip, use Space for playback and use ↑ or ↓ to jump between cuts. The speed and volume controls affect listening only.

Set **I** before a cut and **O** after it. Press Space to rehearse the interval, then ⌥X to clear it. Press Return to edit the shot at the playhead. Escape takes you back to the original shot. Crossing a cut in playback leaves the open scene and its undo history alone. Opening a different scene to edit starts that scene's normal undo history.

The overview prepares the joined mix in the background, including scene sounds, the project soundtrack and enabled tails. Press Space during preparation to start when ready. The playhead can continue over the last still while the tail decays. Reopening an unchanged project view can reuse the last mix within this document. Reopen after changing files externally. Cuts follow the default joined export rate. A joined movie needs compatible shot aspect ratios.

## Score a movie

Use **File → Score a Video…** or drop one local MP4, MOV or M4V onto the Motion canvas. Use a short SDR movie supported by macOS. Arclight copies the movie into assets and puts its first audio track into an editable WAV. An empty scene can receive the movie. A populated scene stays intact and a new scene opens. To skip the original audio, import the file via Assets and choose **All → Video → Score without original audio**.

The picture is a time-varying image layer. Keep that layer in place for a sound-only edit. The original audio can be muted in the timeline. If you will be changing timing, remember that the original audio and picture are separate. This workflow doesn't conform multiple camera angles, HDR or alternate language tracks. Rendered exports re-encode the picture.

## Tune a cue

- Select a sound and press ⌥← or ⌥→ for one frame, adding Shift for six. Drag the body to reposition. Hold Option during drag to bypass snapping. Zoom in until trim handles appear at the edges.
- **Follow** attaches a sound effect to a layer's start. The current timing difference is preserved, including a lead. An internal keyframe or a changed animation curve can move the contact independently. Check the contact again after those edits.
- **Solo** isolates a sound while selected. **Loop clip** sets a work area with context. **Duplicate** creates an independent copy at the playhead. Mute changes export, solo and monitor volume do not.
- Click the speaker on the scene transport for monitor volume and optional **Audio scrubbing**. Step frames or drag the playhead to hear a short sample. Turn it off for quiet positioning.
- Collapse Sounds to see the picture layers. The overview shows peaks across active clips. Use Project to check the mastered sum.

## Direct the next pass

Under the chat menu or **Direction** in the scene inspector, choose **Sound direction** or **Visual style**. Leave any setting on Auto. Sound preferences guide the next creative pass. To change existing arrangements, use the scene's intensity switch or edit individual clips.

Choose Effects for no added music, Pulse for a rhythm driven by action, or Score for a musical line. Try Natural for a recognizable source, Tactile for surface detail, or Stylized for an invented voice. Space controls the suggested listening distance. Describe protected speech, required silence and exceptions in the note.

## Long Codex sessions

The context ring reports the last measured request. Total processed counts repeated input. A confirmed compaction event is shown for the last measured turn. With **Ask Codex to compact at 80%** enabled, the editor requests a lower threshold on subsequent Codex chat turns with a measured model window. The CLI decides when and whether it summarizes. This option leaves the user's global configuration and saved transcript alone.
