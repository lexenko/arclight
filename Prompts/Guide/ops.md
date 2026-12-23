scene_get {scenes:["*"],detail:"tree",section:"nodes"} also supports outline/full and sounds/meta.
scene_apply {edits:[{scene,rev,ops}],strict:true} prevalidates all. Default saves valid scenes and reports failures.
Retry only failed scenes with fresh revisions. Cancellation between saves leaves earlier commits intact.
# scene_apply ops (one scene, atomic)
{"op":"add","node":{...},"before"|"after":"id"}            insert (default on top)
{"op":"set","id":"x" | "ids":[..], "size":140, "fill":null}  merge properties/meta; null removes
{"op":"key","id":"x","prop":"opacity","keys":[[0,0],[0.5,1,"outCubic"]],"replace":false}  merge keyframes by time
{"op":"remove","id"|"ids"}                                  also removes children
{"op":"move","id":"x","before"|"after":"y" | "index":0}    reorder draw order
{"op":"duplicate","id":"x","as":"y", ...overrides}         copies the subtree (children get "-y" suffix)
{"op":"shift","id"|"ids","by":0.5}                           retime (in/out)
{"op":"scene","duration":6,"background":"#111","name":"..","camera":{..},"fog":{..},"post":{..},"size":[w,h],"fps":30}  (null removes)
Pass "rev" (from scene_get / the last result) to refuse writing over a newer edit made in the editor.
