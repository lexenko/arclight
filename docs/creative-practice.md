# Creative exercises for Arclight

[Arclight 0.3.2](../CHANGELOG.md#032---2026-12-28) · [Comparison](comparison.md) · [Built-in guides](../Prompts/README.md) · 28 December 2026

Pick **one** of the 15 exercises. Give the quoted request to an editor or an agent working on a copy. Watch and listen to the original and the edit at normal speed. The linked skills are references. No extra installation is required.

**Starting from a brief?** [Connect the agent before it writes the script](agents.md#start-before-the-script). Pick the moment when the audience should understand what changed. Sketch the visible action and the sound or silence that goes with it on the same timeline. If the script, picture or soundtrack is already approved, keep it fixed and rehearse only the open decision.

**Start with a 6.5-second shot.** [Change a pause](#test-the-turn) to test the story. Then return to the original and [mute one sound](#subtract-one-layer) to hear what it contributes. For product changes, see [what to build on](#what-to-build-on).

| What feels wrong? | Try this first |
| --- | --- |
| The film looks polished but has no point | [Test the turn](#test-the-turn) |
| A cut loses the subject | [Track one object](#track-one-object) |
| Every shot zooms | [Make the camera earn the move](#make-the-camera-earn-the-move) |
| A product blends into the background | [Follow one edge](#follow-one-edge) |
| The cover promises a different film | [Check the promise](#check-the-promise) |
| A contact feels weightless | [Measure the point of contact](#measure-the-point-of-contact) |
| Everything moves at once | [Give the eye a route](#give-the-eye-a-route) |
| The score resolves too early | [Protect the reveal](#protect-the-reveal) |
| The music feels like a loop | [Write the exit first](#write-the-exit-first) |
| The sound effects feel pasted on | [Decide what the sound follows](#decide-what-the-sound-follows) |
| A key detail disappears in the mix | [Subtract one layer](#subtract-one-layer) |
| A spoken edit sounds patched | [Listen across the cut](#listen-across-the-cut) |
| The demo only works with the sound on | [Caption a decision](#caption-a-decision) |
| An animated chart is misleading | [Follow one value](#follow-one-value) |
| Each review asks for a different fix | [Retest one decision](#retest-one-decision) |

## Direction and editing

### Test the turn

**Try it on [The Reply](../Examples/reply.arclight).** The second window turning on could read as an answer, or just another light in the city. That distinction matters more than the detail in the buildings.

> Keep the first signal fixed. Change when the other window answers. Keep the clicks attached. Show each version once to a different viewer and ask what happened before explaining the premise.

**Repeat the edit.** On a fresh copy, [shift the Reply layer](comparison.md#repeat-the-timing-check) 18 frames earlier. In the linked request, set `"by":-0.75`. At 24 fps the first bright frame moved from 94 to 76. All three clicks moved with the light. The 6.5-second shot keeps running, so the earlier answer also leaves a longer ending. Ask separately about the wait and the ending.

**What to look for.** Did anyone describe a conversation? If both look random, change how the second window is introduced before polishing the lighting. If the answer already reads, move on. Save the attempts separately.

**Borrow.** [Director Agent](https://github.com/SHIFT-R/director-agent/blob/dd015f22e03a68f4308b7e0f9524a1d6a63bcb11/SKILL.md) separates the value of a shot from the difficulty of producing it. [Explainer Video Production](https://github.com/calesthio/generative-media-skills/blob/8c85352d5d75d4dcbe58480bd138e37b9742bab1/skills/production/content-formats/explainer-video-production/SKILL.md) asks what a viewer should be able to do after watching. Disney Animation’s [story sketches](https://www.disneyanimation.com/process/story/) and [editorial process](https://disneyanimation.com/process/editorial--sound/) suggest how little finished artwork a useful test needs. Arclight already has [playable first cuts](agents.md#let-the-agent-direct-a-first-cut). Test whether a smaller first decision helps.

### Track one object

> Follow the selected file from the list into the preview. Name its last visible position before the cut and its first position after it. Remove the connecting shot on a copy. Can a new viewer still identify the file?

**What to look for.** A thumbnail, filename and cursor can all move in opposite directions at once. Keeping just the thumbnail still across the cut may be enough. If the connection fails, restore the smallest part of the missing shot. On a shortened cut, account for every frame taken out.

**Borrow.** [Scene geography map](https://github.com/hosnye/directing-cinematic-storyboards/blob/a09cf34b762d7a8c12dd08311be0be37e460361a/.claude/skills/directing-cinematic-storyboards/templates/scene-geography-map.md) records screen direction and positions. [Shot list and visual breakdown](https://github.com/0xhughs/director-skills/blob/35ca0a2b4cd55b0668aa9ea0f40273324b774bb4/skills/shotlist-and-visual-breakdown/SKILL.md) gives each shot a job. [Merge and split decisions](https://github.com/SHIFT-R/director-agent/blob/dd015f22e03a68f4308b7e0f9524a1d6a63bcb11/references/shot-merge-and-split.md) and [Cut List](https://github.com/Benitoow/cinema-skills/blob/b3d96caaf90729f086ce8bfa96654f40fd98e4e5/skills/cut-list/SKILL.md) help decide what information and duration survive a trim. Apply them to [continuity](../Prompts/Practice/Knowledge/continuity.md) and [editing](../Prompts/Practice/Skills/editing.md).

### Make the camera earn the move

> Show the first frame, the moment the viewer learns something, and the landing. Name what the camera reveals. Try the same action from a fixed viewpoint with the same duration and sound.

**What to look for.** A push toward a confirmation badge can hide the object it confirms. Keep the move only if the viewer can say what changed sooner or more accurately. On a product film, try a close view of the consequence instead of another push toward the click.

**Borrow.** [Shot Design](https://github.com/Imaginative-Prompting/claude-video-skills/blob/cd570609001257f46b36d5649e3e96d6e84aec88/skills/shot-design/SKILL.md) ties camera positions to a dramatic purpose. [Remotion Director](https://github.com/QL-4/remotion-director/blob/4c489aaf889f7bce717caef4cead4945314e2e33/SKILL.md) gives people concrete options to react to. Disney’s [layout process](https://www.disneyanimation.com/process/layout/) treats camera placement and rough performance together. A fixed camera is a useful control, even when a source recommends continuous movement.

## Art direction and covers

### Follow one edge

**Try it on [Still Life](../Examples/still-life.arclight).** The rangefinder turns against a red disc. Its black lens has to read against both the camera body and the background.

> Follow the rim of the lens through the turn. Show the same four poses in colour and in grayscale. Find where the rim disappears. Keep the model, movement and framing fixed. Try changing just the direction of the light. Play through the turn again.

**What to look for.** Does the reflection explain the curve of the metal? If the rim only disappears against the disc, test the background value on a separate copy. If it stays visible, leave the lighting alone. A grayscale strip helps isolate brightness. It cannot tell you how the reflection moves.

**Borrow.** [Production Design Direction](https://github.com/calesthio/generative-media-skills/blob/8c85352d5d75d4dcbe58480bd138e37b9742bab1/skills/production/creative-direction/production-design-direction/SKILL.md) uses specific materials and signs of use to keep a product recognizable. [Cinematic Shot](https://github.com/1weiho/skills/blob/32d5067331dbbf43787406ac9b796388e1c78f71/skills/cinematic-shot/SKILL.md) checks whether an edge or shadow still describes the object. Disney Animation separates [surface properties](https://www.disneyanimation.com/process/look-development/) from [shot lighting](https://disneyanimation.com/process/lighting/). That distinction gives the editor two different fixes to try.

### Check the promise

> Choose a title and make two covers from actual moments in the film. Show them at feed size with the title. Ask what each version leads someone to expect. Find the first shot that delivers on each expectation. Drop a cover if the film cannot deliver on it.

**Try it on Still Life.** Compare the angle at 0 s with the more frontal view at 4 s. A title about the depth of the lens might call for a different pose than a title about its front element. Check the words at the bottom and the corner covered by the duration badge. Keep the title fixed when testing the pose.

**Borrow.** [OpenChatCut](https://github.com/0xsline/OpenChatCut/blob/f992924ed294a2488b8f558b9ce2fa90c7329c13/src/agent/skills/video-thumbnail-generator/SKILL.md) starts with evidence in the footage. [Thumbnail Concept](https://github.com/SkillMedev/creator-studio/blob/21980fd85666053f4385fbf254bf960f03d34279/skills/thumbnail-concept/SKILL.md) gives the cover and the title different jobs. Use [YouTube’s title and thumbnail guidance](https://support.google.com/youtube/answer/12340300?hl=en) for accuracy and size. An Arclight preview can reveal obscured type. Only a [live YouTube test](https://support.google.com/youtube/answer/16391400) can report that experiment’s watch time share. It can return no clear winner and excludes Shorts.

## Motion and type

### Measure the point of contact

> On the frame when a pointer lands, mark the tip and the intended target. Inspect two frames either side. Keep the time of contact fixed. Change only the approach so the pointer carries its speed into the next movement.

**What to look for.** The center of a transparent image can be far from the point that touches the surface. Compare tip-to-target distance in canvas pixels. A sudden stop is right for an impact and suspicious during a continuous drag. Check the release at full speed.

**Borrow.** [Kinetic Editorial’s anchor guide](https://github.com/ouerf-man/kinetic-editorial-skill/blob/11f222c61bd89703a90b5417bf86315611032517/references/anchoring.md) measures meaningful points on artwork. The [After Effects speed graph](https://helpx.adobe.com/after-effects/desktop/animate-in-after-effects/speed-between-keyframes/speed.html) distinguishes position from speed. [Apple’s spring demonstration](https://developer.apple.com/videos/play/wwdc2023/10158/) shows how a redirected movement can retain velocity. Arclight’s [motion guide](../Prompts/Practice/Skills/motion.md) already checks contact poses. A useful extension would show the trajectory of a chosen point across the edit.

### Give the eye a route

**Try it on [Three steps](../Examples/three-steps-light.arclight).**

> Keep Plan, Share and Ship in place. Play a copy with only the connecting line animated. Compare it with the original. At the instant Share becomes readable, what else asks for attention?

**What to look for.** Ask someone to repeat the steps in order after one viewing on a phone. If the line steals attention, hold it during the new label and resume it afterwards. If the three cards are meant to be compared together, try revealing them together.

**Try the same idea with type.** Open a copy of [Type in motion](../Examples/type-in-motion.arclight). Select **Match words**, move to 2 seconds and choose **Animate → Change text**. Keep “Make it” and change the ending. Watch where your eye goes when the shared words stay put. Can you read the new ending in one pass?

**Borrow.** [Open Design](https://github.com/nexu-io/open-design/blob/43b970b4769fb848cb8e551e2b03a8d587cf3cfb/skills/motion-design/SKILL.md) distinguishes the main action from reactions and background motion. [Flat 2D Motion](https://github.com/AmeerBashaK/claude-skills/blob/17150bddbb152da971cdcb2858ac924ff1fabbdf/skills/flat-2d-motion/SKILL.md) suggests follow-through for connected parts. IBM Carbon separates [routine and expressive motion](https://www.carbondesignsystem.com/building-blocks/foundations/motion/overview) and explains [how to sequence related elements](https://www.carbondesignsystem.com/building-blocks/foundations/motion/choreography). Apply the distinction to the story, leaving fixed delay values out of the brief.

## Music for picture

### Protect the reveal

> Mark the frame that must stay fixed, the musical accent that should meet it and the sound that can drift. Hold the picture. Compare the current cue with one that reaches the same frame by changing the pace of the approach. Leave the spoken line alone.

**What to look for.** Can listeners tell where the change is coming before it appears? Decide whether that anticipation helps or spoils the reveal. Check the next accent too. Moving every note by the same amount can repair one arrival and damage the next.

**Borrow.** [Logic Pro scene markers](https://support.apple.com/guide/logicpro/use-movie-scene-markers-lgcpfff75e20/12.3/mac/15.6) stay at fixed timecode as tempo changes. [Cubase Time Warp](https://www.steinberg.help/r/cubase-pro/15.0/en/cubase_nuendo/topics/editing_tempo_and_signature/editing_tempo_time_warp_musical_positions_to_time_positions_adjusting_t.html?contentId=o80bqDizDO2~DEsCMFN84g) moves musical positions against clock time. [Ableton Live grooves](https://www.ableton.com/en/live-manual/12/using-grooves/) separate timing from note strength. In Arclight, try the [existing score clock](../Prompts/Practice/Knowledge/scoring.md) on a copy. Treat independent picture and musical anchors as a design experiment.

### Write the exit first

> Use the same original phrase twice. In one version let the foreground instrument finish it. In the other, let a physical sound complete the gesture and leave the last beat open. Keep the picture, start time and overall level comparable.

**What to look for.** Play into the following shot. Which version hands attention to it? If both versions sound equally finished halfway through the film, remove one supporting part before changing instruments. A long ring, a sudden stop and a continuation across the cut have different consequences.

**Borrow.** [Musicwright Compose](https://github.com/m4bwav/musicwright/blob/c7e6d70adb3706fa954e508d931c9d4609465bbc/skills/musicwright-compose/SKILL.md) builds contrast by removing parts from the fullest section. [Orchestral Arrangement](https://github.com/jeffreytse/grimoire-core/blob/5a114c6746d2c17223f21e431c6236af50134b3e/skills/music/composition/skills/design-orchestral-arrangement/SKILL.md) chooses who carries the foreground. [Music Composition](https://github.com/SJY051/music-composition/blob/07cecf9c8fd15249ea3da311dc9a7c7893ff801f/SKILL.md) turns vague feedback into competing musical explanations. [Sound Skill’s music guide](https://github.com/ruminoob/sound-skill/blob/782a9c940cb7cccd80979f0bfce9a6f1f7af8f7c/sound/references/music.md) treats the ending as a choice. [Music Compose](https://github.com/sb-dev/music-production-skills/blob/aa3933bc87f54a48ec018bb868bf6385b340db22/skills/music-compose/SKILL.md) keeps track of what each draft tested.

[Compare a short passage](sound-design.md#compare-mixes) first. For a separate test of tone, open **Sound → Clips** and click a saved part’s note count. [Change the instrument](sound-design.md#choose-an-instrument) while keeping the notes and timing. Match playback loudness and listen with the picture. A mixed recording has no editable instrument parts.

## Sound design and mixing

### Decide what the sound follows

> Give each important sound a reason to exist and a timing reference. Move the answering light six frames earlier. Predict what follows, what stays still and what needs a fresh listen. Check those predictions against the export.

**Try it on [The Reply](../Examples/reply.arclight).**

| Sound | What fixes its timing? | After the move |
| --- | --- | --- |
| Three answering clicks | The Reply layer | Earlier by six frames |
| Three opening clicks | The Call layer | Unchanged |
| Passing train | The shared environment | Keep it running through both signals |

The [export check](comparison.md#what-was-checked) confirmed the click timing. The decision to keep the train continuous is an artistic choice. Now reverse the exercise. With a new, unlocked scene, let an offscreen sound motivate a look or a camera move before drawing the source.

**Borrow.** [Sound Design and Foley](https://github.com/calesthio/generative-media-skills/blob/8c85352d5d75d4dcbe58480bd138e37b9742bab1/skills/production/audio-craft/sound-design-foley/SKILL.md) distinguishes hard contact, loose timing and perspective. [LangChain’s sound skill](https://github.com/langchain-ai/design-agent/blob/8974c5c51d5dfcbdf5e52338b50ad6a658c2a0f2/skills/sound/SKILL.md) records sound intent on visual events. [Film Sound Design](https://github.com/YGSWGJR/film-sound-design/blob/d2f7e62c1451167e78f5983368da29e706e6caf4/SKILL.md) separates onset, peak and tail. [Randy Thom’s account of pre-production](https://www.lucasfilm.com/news/randy-thom-looks-back-on-40-years-with-skywalker-sound/) shows how a sound idea can change the picture. Arclight’s [Follow control](editing-preview.md) handles a layer shift. Choosing what belongs to that layer is the creative task.

### Subtract one layer

> Compare seconds 3 to 5.5 of The Reply three ways. Keep the whole mix, remove the train, then restore the train and remove just the answering clicks. Keep the picture identical. Which version still sounds like two people communicating across a distance?

**What to look for.** If the train provides distance but masks the reply, first change only its level around the answer. If the clicks seem late, compare the sound’s audible attack with the first bright frame. Moving the file start to the flash can still leave a delay inside the recording.

**Borrow.** [Sound Skill](https://github.com/ruminoob/sound-skill/blob/782a9c940cb7cccd80979f0bfce9a6f1f7af8f7c/sound/SKILL.md) asks where the listener is. [Media Production Skills](https://github.com/salomonMuriel/media-production-skills/blob/6ba42845c9d355776fb10091e47ee32e035509fc/skills/sound-design/SKILL.md) checks the transient in the delivered file. [Phantom’s audio diagnosis](https://github.com/fadelabs/phantom/blob/c8cc508cd0fcd5e7a1d98f5be86e9ae8927b75c4/plugin/skills/audio-diagnostician/SKILL.md) separates interference between parts from a level problem. Use [matched playback](sound-design.md#compare-mixes) for preference, then listen at the intended level. Dropping a meter reading alone is no evidence of a better mix.

### Listen across the cut

> Play the last word before the edit and the first word after it. Hold the voice fixed. Compare a continuous room sound across the edit with the original. Then try a brief manual reduction under the quiet word. Change only one thing per pass.

**What to look for.** A gap in the background can reveal a speech cut. Repeated traffic or footsteps can invent another event. Keep any approved manual gain change when experimenting with automatic ducking.

**Borrow.** [iZotope’s room tone guide](https://izotope.com/community/blog/basics-of-room-tone-audio-editing) explains the purpose of a continuous background. [Ambience Match](https://izotope.com/community/blog/how-to-match-ambience-for-film-and-tv-with-rx) distinguishes steady and changing environments. [Premiere’s ducking controls](https://helpx.adobe.com/premiere/desktop/add-audio-effects/adjust-volume-and-levels/automatically-duck-audio.html) show how automatic and manual keyframes interact. In Arclight, start with [the existing mix controls](sound-design.md#check-the-mix). A useful future test is whether a manual speech correction survives a later automatic pass.

## Narration, captions and data

### Caption a decision

> Demonstrate turning on notifications. Replace “click here” with the actual control name. Let the viewer see the resulting state. Check the spoken instruction with the screen covered, then watch on mute. Does either version leave out the result?

**Today.** Use [script import](comparison.md#what-was-checked) to read the words. Inspect a key subtitle in a text layer or an external caption editor. Keep the original cue file. A single corrected layer will not update it.

**Proposed test.** Correct a product name once. Preserve the intended pronunciation and visible spelling. Check line breaks, the gap to the next cue, placement over controls and whether a subtitle gives away a reveal before the cut. Export a timed file and a burned-in copy from the same edits.

**Borrow.** [OpenAI’s speech skill](https://github.com/openai/skills/blob/49f948faa9258a0c61caceaf225e179651397431/skills/.curated/speech/SKILL.md) separates pronunciation and delivery. [W3C’s integrated narration example](https://www.w3.org/WAI/WCAG22/Techniques/general/G226) gives visual information a place in the script. [GitHub Caption QA](https://github.com/github/awesome-copilot/blob/72b50b3a8e3730d0d4f715cb8202740894414f74/skills/caption-qa/SKILL.md) reports problems by cue and delivery profile. [Caption Video](https://github.com/novoads/agent-skills/blob/585dd14e622019b931833efb9c63650d9c2ee3ce/shared/skills/caption-video/SKILL.md) groups words into phrases for a rendered overlay. [Netflix timing guidance](https://partnerhelp.netflixstudios.com/hc/en-us/articles/360051554394-Timed-Text-Style-Guide-Subtitle-Timing-Guidelines) and [DCMP’s captioning tips](https://dcmp.org/learn/225-captioning-tip-sheet) offer different checks for cuts and meaningful sounds. Use the target audience’s requirements.

### Follow one value

**Try it on [Data bars](../Examples/data-bars.arclight).**

> Pick one year. Follow its bar, value and unit through the reveal. Stop halfway, then on the final hold. Could a viewer mistake an animated intermediate count for a recorded observation? Keep the date and units visible while testing a simpler reveal.

**What to look for.** Compare the final labels with the input values. Keep a stable scale across a comparison or show the scale change before the values move. For a change of chart type, try repositioning the same data first and changing the marks second. Check whether a viewer can still point to the same item.

**Borrow.** [data2motion](https://github.com/nolangz/data2motion/blob/f3451dea3864bae3487a7a10b0cd9ca8d5d27cae/SKILL.md) carries source and units with the chart. [Visualization Strategy and Critique](https://github.com/openai/plugins/blob/e9ae26d8afef9899c8e7cf6b3d50b1755d337cf3/plugins/build-web-data-visualization/skills/visualization-strategy-and-critique/SKILL.md) separates measurements from estimates. [Heer and Robertson’s staged transitions](https://idl.cs.washington.edu/files/2007-AnimatedTransitions-InfoVis.pdf#page=2) offer a way to split a difficult transformation. Arclight already has [bar geometry and label checks](layout-checks.md#correct-a-bar-chart). Recognizing the same item across a change still needs a viewer.

## Reviewing the result

### Retest one decision

> Name one frame or time range where the viewer could misunderstand the action. Identify the layer, what the viewer could infer and the smallest edit that would change that inference. Keep the approved material fixed. Replay the same range after the edit and report what remains uncertain.

**What to look for.** Use the same question on both versions. A still can verify placement. Only playback can expose a pause that feels too long. A sound problem requires listening. Keep model observations and viewer decisions in separate notes.

**Borrow.** [Storyboard audit](https://github.com/hosnye/directing-cinematic-storyboards/blob/a09cf34b762d7a8c12dd08311be0be37e460361a/.claude/skills/directing-cinematic-storyboards/references/audit-system.md) ties a finding to a precise shot. [Motion Graphic](https://github.com/hculap/skill-motion-graphic/blob/8f710eeef1aad6468286848a391638bc2ad7b3f2/SKILL.md) revisits timestamped frames. [Editing and Montage](https://github.com/calesthio/generative-media-skills/blob/8c85352d5d75d4dcbe58480bd138e37b9742bab1/skills/production/post-production/editing-montage/SKILL.md) makes each shot earn its duration. [Production workflow](https://github.com/Murphy-0631/ai-film-industrial-workflow/blob/d848b39f9d65b971cdc77b9706421b0d30233f37/SKILL.md) protects earlier approvals. A useful review can end with “keep it”. Avoid importing mandatory round counts, fixed loudness recipes or one sound per cut into every project.

## What to build on

These are proposals. Try the first two in the existing editor before changing the tools.

| Existing capability | One change to try | How to decide |
| --- | --- | --- |
| [A playable first cut](agents.md#let-the-agent-direct-a-first-cut) | [Rehearse one uncertain moment](#test-the-turn) at two timings. | Can a viewer explain what changed without a hint? |
| [Mix comparison](sound-design.md#compare-mixes) | [Remove one layer](#subtract-one-layer) before asking for new sounds. | Does the action still read? Does the space disappear? |
| [Motion keys](../Prompts/Practice/Skills/motion.md) | Plot the [tip of a pointer](#measure-the-point-of-contact) through the cut. | Does the tip meet the button on the intended frame? |
| [Score clock](../Prompts/Practice/Knowledge/scoring.md) | [Pin an accent to a frame](#protect-the-reveal) while editing the lead-in. | Check both that frame and the next accent after a tempo edit. |
| [Script text](comparison.md#editable-captions) | Keep [editable subtitle cues](#caption-a-decision) with their times. | Do the movie and subtitle file agree after a trim? |

## Try the native tools

The following requests were checked with the [Arclight 0.3.2 MCP server](agents.md#connect-an-ai-agent). The first guide also works without a project. You can read it from the command line with `arclight prompts story,world`. Use copies of the examples for the project checks below.

| When | Request a built-in guide |
| --- | --- |
| Starting with an open brief | `guide` with `{"topic":"story,world"}` |
| Blocking or cutting a shot | `guide` with `{"topic":"art_direction,editing,continuity"}` |
| Surface or lighting trouble | `guide` with `{"topic":"colour_script,illumination,value"}` |
| A move feels wrong | `guide` with `{"topic":"motion,timing,animation"}` |
| A cue fights the image | `guide` with `{"topic":"scoring,spotting,foley,mixing"}` |
| A word or value is hard to follow | `guide` with `{"topic":"typography,legibility,data"}` |

With a project open, send `{"query":"instruments","source":"local"}` to `sound_search` for the offline voices and pitch ranges. Searching for `acoustic guitar` returns two acoustic options. Searching for `guitar` includes the electric option as well.

<details>
<summary>Reproduce the local check on The Reply</summary>

Open an unmodified copy of The Reply. Send each line below separately to `mix_check`. The last two temporarily omit sounds. To hear the changes, use [Sound’s mute and comparison controls](sound-design.md#compare-mixes) or play separate exports. The reports alone cannot tell which version a listener prefers.

```jsonl
{"scene":"main","picture":true,"from":3,"to":5.5}
{"scene":"main","picture":true,"from":3,"to":5.5,"omit":["last-train"]}
{"scene":"main","picture":true,"from":3,"to":5.5,"omit":["reply-1","reply-2","reply-3"]}
```

Use `render_frames` with `{"scene":"main","around":3.9166666666666665}` to inspect five frames around the first reply. Use `review_cut` with `{"scene":"main"}` to see the whole scene in context.

To [check synchronization](sync-check.md), pass the three bright frames as seconds to `mix_check`. The check isolates the three sounds. It does not locate the flashes for you.

```jsonl
{"scene":"main","sync":{"times":[3.916667,4.458333,5],"ids":["reply-1","reply-2","reply-3"],"toleranceMs":40}}
```

**Local result.** The frame strip covered frames 92–96 at 24 fps. The three isolated attacks registered 5, 5 and 4 ms before their target frames. The 40 ms tolerance was chosen for this test. The loudness value covers the whole scene. The saved scenes and source media stayed identical.

</details>

<details>
<summary>Check light and cover poses on Still Life</summary>

Send `{"scene":"main","times":[0,2,4,6],"values":true,"scale":0.17}` to `render_frames`. On a disposable copy this returned four colour frames and four small grayscale studies in the same order.

For the cover check, the test added a thumbnail page named `poses` to the copy. Two 1920 × 1080 artboards used the original layers with the rangefinder’s vertical position and rotation frozen at 0 s and 4 s. The request `thumbnail_render` with `{"thumbnail":"poses","feed":true,"scale":0.17}` showed the artboards and two 360 × 202 feed previews. Creating the page adds it to the project. Previewing the page needs no channel connection.

</details>

[Return to the comparison](comparison.md#what-to-test-first) · [How to judge the first attempt](comparison.md#first-cut-quality)
