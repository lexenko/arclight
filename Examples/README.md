# Editable examples

## The Reply

[![Two windows exchange flashes across a snowy courtyard](../docs/assets/demo.gif)](reply.arclight)

What changes if the other window answers almost immediately?

1. [Download the repository ZIP](https://github.com/xndrpr/arclight/archive/refs/heads/main.zip) and unzip it, or use your local checkout.
   Copy [`Examples/reply.arclight`](reply.arclight) to your Movies folder. Keep the whole folder together.
2. In Arclight, choose **File → Open** and select the copy. Press **Space**. Listen for the distant train and two sets of clicks.
3. Expand **Far facade** in the timeline. Drag the middle of the **Reply** layer 30 frames to the left.
   At 24 fps, that moves the start from 3.875 to 2.625 seconds. Play it again.

The shot uses 6.5 seconds of moving footage from [*Is Anybody There?*](https://cdn.jsdelivr.net/gh/xndrpr/arclight@7ab07f6d625123657daa417f8c1cf1e7bdb4afad/docs/film/is-anybody-there.mp4).
The window lights and sound cues were rebuilt for this exercise. **Near facade** and **Far facade** hold the motion
of the two buildings. **Call** and **Reply** animate the lights. The three **Reply** clicks use [Follow](../docs/editing-preview.md#tune-a-cue)
so they move with the layer. Moving an individual opacity keyframe leaves the clicks in place.

The train and switch are CC0 recordings by [Oneirophile](https://freesound.org/people/Oneirophile/sounds/141835/) and
[Crinkem](https://freesound.org/people/Crinkem/sounds/496330/) from [Arclight’s Foley collection](../Prompts/Practice/Library/Foley/README.md).

## Technique studies

Each project works offline. Open a copy and try one change.

| Project | Try this |
| --- | --- |
| [Type in motion](type-in-motion.arclight) | Select **Match words**, put the playhead at 2 seconds and choose **Animate → Change text**. Enter a new ending for “Make it”. The opening words stay in place. |
| [Kinetic type](kinetic-type.arclight) | Change a word reveal to a character reveal and adjust the easing. |
| [Data bars](data-bars.arclight) | Scrub the ridership chart and compare the counter with the growing bars. |
| [Spotlight crowd](spotlight-crowd.arclight) | Follow the counter as lights sweep through the crowd. Change the camera move. |
| [Logo sting](logo-sting.arclight) | Retime the camera push and light flashes separately. |
| [Lower third](lower-third.arclight) | Hide the backdrop and export a transparent ProRes overlay. |
| [Quote card](quote-card.arclight) | Adjust a line mask to change when the text appears. |
| [Three steps](three-steps-light.arclight) | Retime the connectors between cards. |
| [Studio room](studio-room.arclight) | Move the spotlight and change the depth of field. |
| [Night Watch](night-watch.arclight) | Move the `cutter` group to reposition the sailboat. |
| [Alpes](social-vertical.arclight) | Change a theme colour or [add sound to the train crossing](../docs/sound-design.md). |
| [Still Life](still-life.arclight) | Rotate the rangefinder model and adjust its lighting. |

Still Life includes a GLB adapted from [Camera 01](https://polyhaven.com/a/Camera_01) by Rajil Jose Macatangay
([CC0](https://polyhaven.com/license)). The loose strap and transmissive glass are omitted to show the lens assembly.

## Render from the command line

From the repository root with the app installed in `/Applications`, run these commands. Choose a new output folder for each export.

```sh
app=/Applications/Arclight.app/Contents/MacOS/arclight
"$app" validate Examples/reply.arclight
"$app" check Examples/reply.arclight
"$app" export Examples/reply.arclight --format mp4 --out exports/reply/
```

[Command line reference](../docs/projects.md) · [Connect an agent](../docs/agents.md#connect-an-ai-agent)
