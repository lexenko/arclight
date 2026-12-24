# Mixing · protect the foreground

Start with what must be understood. Keep its level stable while placing competing sounds around it. Build distance through relative level, detail and room. Preserve quiet when a foreground event leaves. A bed can bind cuts, or mask the smallest thing that matters ([Walter Murch](https://transom.org/2005/walter-murch/)).

For speech, audio_analyze {scene,markers:"phrases"} locates pauses locally. Fit accents around words. Lower or thin a competing layer before reaching for duck. In one [AES commentary study](https://aes.org/publications/elibrary-page/?id=20308), listeners' preferences varied. The authors proposed gaps of at least 10 LU for music and 15 LU for ambience. These are starting points for sustained backgrounds under commentary. Check actual overlap, especially midrange detail. An isolated transient needs its own judgement.

## Try it

Compare the busiest interval with the sparsest. Look at the sum under speech. If space has vanished, mute the least informative layer and run mix_check again. For an important gesture under speech compare its first and last contacts against the voice in those same windows. If only its end survives, adjust the start, spectrum or relative level until the listener can follow the change. A solo cannot verify this balance. Check clipped tails, masked words, abrupt starts and repeated endings. Measure after export when possible. Follow the delivery brief. [EBU R128](https://tech.ebu.ch/docs/r/r128.pdf) covers broadcast. Leave loudness unset unless there is a target.

- One scene audio reference, plus sounds with individual ids. as:"audio" replaces the reference. Preserve it unless explicitly changing it. level sets the loudest short window relative to the reference integrated level (for effects without a reference, quieter overlapping music or −16 LUFS), before ducking. Inspect the resulting gain. Gain caps at 4.
- scene_apply sound clips take src, id, offset, trim, length, gain, fadeIn, fadeOut, mute, role, pan, duck (dB), pitch, rate, reverse, highpass, lowpass, eq [low,mid,high], width, reverb, space and automation [[seconds,gain],…] before trim. project_update replaces the entire absolute-time soundtrack. Keep existing entries.
- Follow guide("sound") for musical scope. Add narration only on request. Local voice_generate uses system voices. Paid sound_generate, fal voices and audio_transcribe require permission. Only use audio_review on request with upload approval for each excerpt up to 15 s. Attribute its conclusions. Check audio_jobs for estimates.
