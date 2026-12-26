scene_get {scenes:["*"],detail:"tree",section:"nodes"} also supports outline/full and sounds/meta.
scene_apply {edits:[{scene,rev,ops}],strict:true} prevalidates all. Default saves valid scenes and reports failures.
Retry only failed scenes with fresh revisions. Cancellation between saves leaves earlier commits intact.
# scene_apply ops (one scene, atomic)
{"op":"add","node":{...},"before"|"after":"id"}            insert (default on top)
{"op":"set","id":"x" | "ids":[..], "size":140, "fill":null}  merge properties/meta; null removes
{"op":"key","id":"x","prop":"opacity","keys":[[0,0],[0.5,1,"outCubic"]],"replace":false}  merge keyframes by time
{"op":"bars","zero":120,"end":820,"maximum":10,"decimals":0,"rows":[{"bar":"b","label":"n","value":7}]}  update native rects and labels together (guide("data"))
{"op":"remove","id"|"ids"}                                  also removes children
{"op":"move","id":"x","before"|"after":"y" | "index":0}    reorder draw order
{"op":"duplicate","id":"x","as":"y", ...overrides}         copies the subtree (children get "-y" suffix)
{"op":"shift","id"|"ids","by":0.5}                           retime (in/out)
{"op":"scene","duration":6,"background":"#111","name":"..","camera":{..},"fog":{..},"post":{..},"size":[w,h],"fps":30}  (null removes)
Pass "rev" (from scene_get / the last result) to refuse writing over a newer edit made in the editor.

# Adapting an existing cut
Use scene_refit for aspect changes and longer text. Inspect the source and choose a new composition. It edits one scene in place, keeps the project canvas and preserves timing, sound and layer ids. x/y set the first local key or static position in parent space. scaleBy multiplies the whole scale curve. Move groups intact. Set width or height on static shapes and images. Fit plain text to local width, optional ink height and maxLines. maxSize defaults to the current size. A shared name uses the tightest fit across titles. Use the full replacement string and let Core Text wrap it.

For root artwork, contain:[left,top,width,height] centers the entire motion in a chosen box with one proportional scale. Use it alone on that root. Allow space for neighbouring type.

{"scene":"launch","rev":2,"size":[900,1200],"insets":[60,100,60,100],"brand":true,"separate":[["photo","heading"]],"layers":[{"id":"photo","contain":[60,100,780,620]},{"id":"heading","x":450,"y":810,"align":"center","fit":{"width":760,"minSize":52,"maxLines":3,"shared":"display"}}],"dryRun":true}

Omit dryRun to save once clear. All artwork is checked by default. For intentional edge bleed use allLayers:false to constrain text only. layout_check accepts the same insets, brand, typeRules and separate pairs. Use allLayers:true there to include artwork. Read any measurement limits and inspect the rendered result.
