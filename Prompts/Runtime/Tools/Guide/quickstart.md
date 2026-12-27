# Quickstart
{{filmStart}}

Canvas: 1920x1080 default, origin top-left, y points DOWN. Stay inside safe margins (x 80…1840, y 80…1000). Unknown keys fail validation.
Anchors: text puts x at its align point (left/center/right) and y at the TOP of its capitals; rect/ellipse/box/image/symbol are CENTERED on (x, y); line starts at (x, y) and uses "to":[dx,dy]; model uses center or "pivot":"bottom".
Timing: in and out are SCENE seconds; keyframes {"k":[[t,v],[t,v,"outExpo"]]} use LAYER-LOCAL t = T - in. Set explicit out on beat layers/groups before the next beat starts so titles never overlap. Easings: linear, hold, spring, outExpo, outCubic, outQuart, outBack, inOutCubic. Expressions: {"expr":"clamp(t/0.6,0,1)"}.
Tokens: $fg, $bg, $muted, $accent, $display, $body (or "$fg@25" alpha); fonts default cleanly to "Helvetica-Bold".

## Core layer shapes (nodes)
text: {"id","type":"text","text":"72%","size":120,"font":"Helvetica-Bold","color":"$fg","x":960,"y":540,"align":"center","in":0,"out":2.2}
  Count-up: "text":"{v}%","value":{"k":[[0,0],[1.2,72,"outExpo"]]},"tabular":true.
  Reveal: "reveal":{"by":"word","stagger":0.08,"duration":0.4,"ease":"outExpo","from":{"opacity":0,"y":28}} (keep stagger 0.04–0.12 so words stay spaced).
shape: "shape" is "rect" | "ellipse" | "line" | "bezier" (use "shape":"rect","radius":8 for rounded boxes).
  Rect/ellipse: {"id","type":"shape","shape":"rect","width":300,"height":16,"radius":8,"fill":"$accent","x":960,"y":540}.
  Line: {"id","type":"shape","shape":"line","x":760,"y":600,"to":[400,0],"stroke":"$accent","strokeWidth":6,"trim":[0,1]}.
  Cubic curve: use "shape":"bezier" with c1, c2 and to as [dx,dy] offsets from the start. See guide("shape").
group: {"id","type":"group","in":0,"out":2.5} with child layers using "parent":"<groupId>".
image / model: {"type":"image","src":"file.jpg","x":960,"y":540,"width":400,"height":300,"fit":"cover"} | {"type":"model","src":"prop.glb","x":960,"y":900,"z":1200,"size":360,"pivot":"bottom"}.

## 3D space rules
box room: {"id":"room","type":"box","x":960,"y":540,"z":1200,"size":[2600,1300,3000],"inside":true,"color":"#cfc8bc","shade":0.45}.
  Floor y = room.y + room.size[1]/2 (1190 above). Place standing boxes at y = surfaceY - height/2 (no sinking/floating).
  Camera {"position":[x,y,z],"target":[x,y,z],"fov":42} MUST stay inside room bounds.
  Whole-object keyframes (camera, fog, post): pass ONLY {"k":[[0,{"position":[760,500,80],"target":[960,670,1380],"fov":42}],[6,{"position":[1020,580,580],"target":[960,670,1380],"fov":42},"inOutSine"]]} — put dof inside each keyframe and NEVER mix "k" with sibling keys or nest "k" inside camera.position.
  Light pool {"type":"light","x":x,"y":surfaceY,"z":z,"pool":{"radius":240,"color":"#FFC890","intensity":2,"blend":"light"}} sits ON the lit surface.
  2D types placed in 3D need "3d":true; leave it off for crisp 2D title overlays. Keep post.grain <= 0.03 on dark 3D walls and give heroes clear light contrast.

## Inspect, style & motion craft
Before changing or extending an existing scene, inspect its outline (`scene_get`) AND see how it actually looks (`render_frames`).
For a new aspect or longer copy use scene_refit (guide("ops")). For delivery constraints run layout_check on the saved revision with the specified insets in left, top, right, bottom order. Use brand:true for a locked theme, continuous for UI swaps, and bars for exact chart values (guide("data")). Check reported frames and the settled render.
Follow `<visual_style>` and the brief. Choose techniques per element and keep what needs independent motion editable. See guide("direction") for look exploration, guide("symbols") for custom artwork and guide("motion") for choreography. Use style_set for approved decisions and explicit project preferences.

## Free library, sound & verification loop
Free 3D/textures (Poly Haven): library_search {query, kind:"model"|"texture"} → library_import {id, kind:"model"|"texture", scene?, size?} (kind MUST match!).
Sound: guide("sound") → sound_search / sound_import (recordings) or sound_phrase (score and gestures) → mix_check {scene}.
Updating camera/post/fog via scene_apply uses {"op":"scene","camera":...,"post":...,"fog":...} (NOT "set" on node id "post").
For a new scene build all layers in one scene_create call. For revisions prefer scene_apply. A plain scene_create overwrite replaces the whole scene, erasing its soundtrack. To replace every layer of a scored scene while keeping its audio, read the current scene first, then use scene_create with id and copy_from both set to that scene ID, overwrite:true and the complete new nodes array. Reapply any scene theme and draft flag explicitly because copies reset both. Verify the saved sounds and timing before export.

Fix any critic errors returned in checks immediately via scene_apply (ops: add, set, key, remove, move, duplicate, shift, scene, sound). Check render_frames across beats including the opening and final pose. Use around in seconds for adjacent frames at a risky contact and values:true to inspect value structure. For uncertain details inspect a 1:1 crop with time and focus (node id) or region ([x,y,w,h]). Export only if requested.
