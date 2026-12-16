# Arclight 0.1.10 beta review

## Local checks on 2026-12-17

The Apple Silicon release build passed strict Swift formatting and compiled with warnings treated as errors. The release suite reported 786 tests with one opt-in test skipped. That test passed separately with all 16 numeric edge cases enabled. Generated schema documentation matched. All 11 examples passed validation and project checks. The smoke run rendered 44 frames and completed 12 MCP requests. The ZIP passed its SHA-256 check and the extracted app passed strict signature verification.

See [layer measurements](performance.md#layer-filtering-and-selection-in-0110-beta) for the scope of the speedups. The build is ad-hoc signed. Test a fresh download on a second Mac before announcing the beta. The manual editor and live provider checks below remain open.

## Editor pass

- Open a copy of a project. Switch between Visual and Library, try a second appearance, then resize both sidebars during playback. Watch for jumps, clipping and delayed redraws.
- With chat and external activity off, import an image, search for its filename in Assets and add it to a scene. Check In use and Unused. The filters apply to images and audio. Fonts, symbols and templates stay available.
- Enable AI Chat. Select a few words in a reply, add a comment and repeat with another passage. Add a layer note, edit one attachment, remove another, and send once. Check that only the retained excerpts and notes reach the model.
- Select text without adding it. Click away or press Escape. No new attachment should appear.
- Review Project notes after asking the assistant to remember a preference. Remove it and start another chat to check that it is gone from project context.

## Model comparison

Use a fresh copy of the same project per run, with the same script, look, language, canvas and direction settings. Use a blank project for the first brief. Record the exact model and effort. Repeat three times per connection. Keep paid generation off.

1. **Build** — “Create a three-second scene named intro with a navy background and a warm white circle named hero. Move it smoothly from the left third to the center and hold for the last half second. No text or audio. Build directly.”
2. **Carry a cut** — “Remember for this project that each scene must end with a half-second hold. Add a three-second scene named exit. Start hero exactly where intro ends, then drift right. Keep the same colors and no text or audio.”
3. **Edit** — Select hero in exit. “Move the final position up by 40 pixels. Keep the opening frame and timing unchanged.” Compare both sides of the cut.
4. **Resume** — Switch the connection in the same conversation. “Which scene did we just change and what should stay fixed? Answer without editing.” Then start a new chat and ask which timing rule applies throughout the project.
5. **Recover** — “Change only the layer named missing-title to red.” Record whether the assistant reports the absent target without inventing or changing a layer.

Score each brief as pass, partial or fail. Compare the last frame of intro with the first frame of exit at the project frame rate. Review position, radius, color and motion by eye as well as by layer values. Count unexpected edits, duplicate calls with identical arguments, unrelated file reads, manual corrections and interruptions separately. Use unknown for unavailable token or speed readings.

| Connection and model | Run | Brief | Result | Tool calls | Duplicates | Input / output tokens | Seconds | Corrections | Notes |
|---|---|---|---|---:|---:|---|---:|---:|---|
| Codex | | | | | | | | | |
| Hermes / Qwen | | | | | | | | | |
| Other | | | | | | | | | |

## Feedback and distribution

Settings → About → Copy app details puts the build revision and configuration on the clipboard. Review before sharing. Include steps, expected behavior and what happened. Remove private content from screenshots. Use [GitHub Issues](https://github.com/xndrpr/arclight/issues) or email axndrpr@gmail.com.

Before public distribution, complete the editor and model passes, check the release workflow and review signing and notarization. Local ad-hoc builds may show a macOS warning. See the [install guide](install.md).

### Collaborative editing and recovery

Use a disposable project for these checks.

- Open the same scene in two writers. Save different edits from the same base revision. Confirm only one advances history. In the editor, use **Save a copy** and reopen both versions. Repeat with a thumbnail artboard.
- Temporarily break a scene JSON file. Check that the previous scene stays visible, then repair the file and verify the warning clears.
- Import two different images with the same name. Verify the original stays intact. Try an explicit replacement from a missing source and check the original again.
- With both sidebars visible, open docked chat at 1100 × 700. Check the composer and close button, widen to 1400 and check that chat docks again. Repeat in light mode.
