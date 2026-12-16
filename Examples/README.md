# Arclight examples for illustration, motion graphics and 3D animation

Eleven editable Arclight projects. Each folder contains a project file and scene JSON. Some also include vector symbol packs or local media. Copy the whole folder to keep those assets together.

## Start with the artwork

| Project | Try this edit |
| --- | --- |
| [Night Watch](night-watch.arclight) · [Frame](../docs/assets/example-night-watch.jpg) | Move the `cutter` group to reposition the whole sailboat. The beam, birds, sky and reflections have independent keyframes. |
| [Alpes](social-vertical.arclight) · [Frame](../docs/assets/example-social-vertical.jpg) | Scrub to 3.8 seconds for the train crossing. Change `alpineRed`, `pine` or `snow` in the theme to recolour the poster. |
| [Still Life](still-life.arclight) · [Frame](../docs/assets/example-still-life.jpg) | Rotate the 3D rangefinder, change its light direction, or edit the two title layers. |

The camera in Still Life is [Camera 01](https://polyhaven.com/a/Camera_01) by Rajil Jose Macatangay, from [Poly Haven’s CC0 collection](https://polyhaven.com/license). The 1K glTF and textures are bundled as a single GLB. The loose strap and the transmissive glass surface are omitted from the visible model so you can see the lens assembly. The model needs no network connection.

## Sound design exercise

[Add sound to the Alpes railway poster](../docs/sound-design.md). Start with the silent animation and build a train pass with separate layers for distance, rhythm and ambience.

## More techniques

| Example | What it shows |
| --- | --- |
| [kinetic-type](kinetic-type.arclight) · [Frame](../docs/assets/example-kinetic-type.jpg) | A red, black and white type manifesto: char, word and line reveals, full-frame slab wipes, spring and bezier easing (Brutalist). |
| [data-bars](data-bars.arclight) · [Frame](../docs/assets/example-data-bars.png) | A ridership report: a counting headline, a percentage delta and six bars growing from a baseline with counting labels (Midnight). |
| [spotlight-crowd](spotlight-crowd.arclight) · [Frame](../docs/assets/example-spotlight-crowd.jpg) | A 3D crowd where exactly 38% light up in a cascade, with fog, depth of field, a camera dolly and a counter that follows the lights (Ember). |
| `quote-card` | A magazine-style quote card with masked line reveals, hairline rules drawn on and a slow push-in (Editorial). |
| `lower-third` | A broadcast name and role over a bokeh backdrop; hide the backdrop group to export a transparent ProRes overlay (Gruvbox). |
| `logo-sting` | A five-second sting for a fictional brand: a custom symbol flies in in 3D, with a camera push, light flashes and a fade to black (Glacier). |
| [three-steps-light](three-steps-light.arclight) · [Frame](../docs/assets/example-three-steps-light.png) | A light-theme explainer: three rounded cards spring in, connectors draw on and the last step gets a check (Pastel with Optima). |
| [studio-room](studio-room.arclight) · [Frame](../docs/assets/example-studio-room.jpg) | An editorial 3D studio room (`box` with `inside: true`), warm amber spotlight pool, fog, depth-of-field camera move and non-overlapping 2D title beats. |

The name in brackets is the theme preset the example uses. All fonts ship with macOS.

## Open

Open a folder in the editor with **File ▸ Open**, or connect an AI agent over MCP with
`arclight mcp --project Examples/<name>.arclight`.

## Render from the command line

```sh
arclight validate Examples/night-watch.arclight
arclight check Examples/night-watch.arclight
arclight render Examples/night-watch.arclight --time 3.8 --out night-watch.png
arclight render Examples/social-vertical.arclight --time 3.8 --out alpes.png
arclight export Examples/still-life.arclight --format mp4 --out exports/
```

Copy an example before editing it if you want to keep the original.
