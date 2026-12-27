# Delivery checks for short 2D scenes

Use these tools in editor chat or through MCP. They operate on native layers. The same scene opens in the inspector and timeline without a design template or a new file format.

## Check the saved revision

Give `layout_check` the actual delivery constraints. This example requires two successive headings to share a nominal type size and limits them to two lines. It also protects a pair of status labels during a handoff.

```json
{
  "scene": "demo",
  "insets": [60, 90, 60, 120],
  "brand": true,
  "typeRules": [{"ids": ["intro", "closing"], "minSize": 52, "maxLines": 2, "sameSize": true}],
  "continuous": [["pending", "ready"]],
  "separate": [["illustration", "intro"]]
}
```

- Insets are left, top, right and bottom in canvas pixels. Zero is the default. The scan uses the active language, scene dimensions, frame rate, layer in/out times and parent transforms. Frame numbers start at zero. A finding reports a worst frame per issue, so run the check again after a correction.
- Text uses Core Text glyph ink per line. The scan checks overlapping line boxes and effective font size after scaling. Use `minSize` for every text layer or `typeRules` for individual roles. Each text ID can belong to one role. `sameSize` compares the layer’s local size across shots.
- Use `allLayers:true` to include artwork in margin checks. Use `separate` for pairs of elements that must stay apart, including groups. This allows deliberate overlaps such as type on a button.
- `continuous` checks for intervals between label states when none reaches 50% effective opacity. It includes parent opacity and the text paint’s alpha. Initial and final fades are allowed. Each state must appear. For a swap between stills, supply a group containing only image layers. The check uses image bounds, the viewport and layer opacity. Inspect the rendered pictures for transparent pixels and occlusion.
- `brand` compares authored text fonts, background and layer paints against the project theme, including scene overrides, key values, runs and gradient stops. It ignores alpha variations, tween colors and pixels inside assets. Use tokens for elements that should follow a rebrand.
- The result describes geometry. Inspect frames for occlusion, contrast, readability, unsupported artwork and effects. A text collision can be intentional. Masked, per-glyph, curved, projected or otherwise unmeasurable elements can require manual review. The scan stops above 7,200 frames or one million evaluated layer frames. By default, unrelated artwork is skipped before counting the layer frames. Use `allLayers:true` for a full scan.

## Adapt a working copy

Read `scene_get` and inspect `render_frames` first. Use `scene_refit` with the current revision. It acts on one scene in place and leaves project-wide dimensions unchanged. A new aspect may require exporting that scene separately from other shots.

```json
{
  "scene": "demo",
  "rev": 4,
  "size": [900, 1200],
  "insets": [60, 90, 60, 120],
  "dryRun": true,
  "layers": [
    {"id": "illustration", "contain": [60, 100, 780, 560]},
    {"id": "intro", "x": 450, "y": 750, "align": "center",
      "fit": {"text": "Make room for the whole team.", "width": 760, "height": 230,
              "minSize": 52, "maxLines": 2, "shared": "headline"}},
    {"id": "closing", "x": 450, "y": 750, "align": "center",
      "fit": {"width": 760, "height": 230, "minSize": 52, "maxLines": 2, "shared": "headline"}}
  ]
}
```

Set the shot timing in the source scene. In the example the two headings occupy different shots. A dry run returns the proposed sizes and clearance. Omit `dryRun` to save one revision when the checks pass. Invalid placements, a failed fit, stale input or incomplete coverage leave the original intact. The same layout constraints apply, with artwork included by default. Set `allLayers:false` for a text-only safe area when artwork intentionally bleeds.

- `x` and `y` position the first key in parent space and translate the remaining keys by the same amount. `scaleBy` multiplies both axes and all scale keys. `width` and `height` edit static rectangle, ellipse or image dimensions.
- For root artwork, use `contain` alone with left, top, width and height. It fits the union of all visible poses into the box, centering and uniformly scaling the art and its travel. It preserves child layers, rotation, easing and key times. Check the final action with the surrounding copy.
- `fit` changes local size and wrap width on plain, static type. It retains the original string unless given replacement text. Specify a minimum size, line limit and local width. Optional `maxSize` defaults to the current whole-pixel size. A shared name selects one size for the entire set. Fit tries to balance the lines without adding manual breaks. Set `balance:false` for the full wrap width. Edit rich runs, translated strings and counters at their source.

## Correct a bar chart

Start with styled, untransformed root rectangles and value labels. Set the thickness and cross-axis positions and stagger the bars using their own in-points. Send an operation like this in the `ops` array of `scene_apply`.

```json
{
  "op": "bars", "zero": 320, "end": 1320, "maximum": 100,
  "decimals": 1, "suffix": "%", "grow": 0.7, "labelGap": 16,
  "rows": [
    {"bar": "west", "label": "westValue", "value": 27.5},
    {"bar": "east", "label": "eastValue", "value": 48.6}
  ]
}
```

The operation replaces the centers and lengths on the value axis, plus the label text or static counter values. The fixed edge stays at zero. The direct labels sit beyond the final tips if you supply `labelGap`. Without it their positions stay unchanged. Omit `grow` for static geometry. With `grow` the duration is in seconds from each bar’s in-point. The resulting keys are ordinary editable animation. Repeat the operation to change data.

Check independently against the source numbers. Pass `layout_check` a `bars` object with the scale, formatting and rows above. Remove `op`, `grow` and `labelGap`. Add `from` in scene seconds to check the entire final hold. It otherwise checks the last frame. Both edges must be within one pixel and the formatted values must match exactly. Supply numbers representable at the requested precision of zero to six decimal places, between zero and the positive maximum. For columns set `vertical:true` and use screen y coordinates, usually with `end` above `zero`. Verify ticks, categories, units and source copy in the render.
