# Lighting a shot

Choose the first thing the eye should find. Give the bright patch a reason to be there, such as a window catching a cheek or a dial lighting a hand. Keep a quieter area for the silhouette and any words. Check the frame small and in greyscale before adding glow.

## Make a source and its spill

On a shape, text, box or model, `"emissive":3` adds three times the unshaded linear colour. A box face can override the box, even with zero. The range is 0–8. Bright warm colours give a hot core. Black stays black. Emission makes the surface luminous. Paint the spill separately.

For layered artwork, put two radial shapes around the source. Try this one over a dark plate, then repeat at four times the radius with a much fainter centre.

```json
{"id":"spill","type":"shape","shape":"ellipse","x":960,"y":540,"width":320,"height":320,"blend":"screen","fill":{"radial":[0,0,160],"stops":[[0,"#ffac5680"],[1,"#ff701000"]]}}
```

For parallax, give a plate a depth map with image_depth. Place mist between the camera and the relief. On 3D shapes and images, including reliefs, use screen for haze, add for sparks and multiply at low opacity for shadows. Solids hide these cards. The cards write no depth. Keep effects and adjust on 2D layers.

In a 3D set, set `kind` (`"point"` or `"spot"`), `color`, `intensity`, `range`, and optional `target: [x,y,z]` (`innerAngle`/`outerAngle`) on a `type:"light"` node to illuminate boxes and models per pixel (up to 8 active lights per frame), with optional `beam` or widening `cone` volumetric shafts carrying subtle drifting dust. Set scene `ambientSky` and `ambientGround` for colored hemisphere fill, and `roughness` on boxes and models for highlight softness. Legacy floor-pool lights (without `kind`/`range`/`target`) still work as ground decals: set `y` to the tabletop or floor, use `"light"` blend over textures and `"add"` over near-black. For intricate silhouettes, consider library_import, model_generate or a relief plate.

## Finish and check

Try this post object for cool shadows around a warm practical in a layered film.

```json
{"tonemap":true,"gradeOverlay":true,"temperature":0.1,"shadowTint":"#365688","highlightTint":"#ffbc78","bloom":{"intensity":0.24,"threshold":1,"levels":5,"halation":0.45},"vignette":0.24,"grain":0.012}
```

Bloom samples both layers. At threshold 1 in an emissive scene, ordinary white stays below the glow cutoff. Lower thresholds invite type and paper into the halo. Halation warms the broad scatter at three or more levels. Tonemap rolls off bright peaks. Leave gradeOverlay off to keep 2D labels outside the grade. Temperature runs from −1 to 1. Reduce a tint's hex alpha for a lighter touch.

Compare render_frames with bloom off and on. Check that the source still has a sharp centre, the spill follows it through the move, and the audience can read the words.
