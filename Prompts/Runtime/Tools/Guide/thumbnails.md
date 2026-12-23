# Thumbnails (YouTube thumbnails)
A thumbnail page (thumbnails/<id>.json) holds artboards: still images such as the 1280x720 thumbnail, its A/B variants and a 1080x1920 Shorts cover. An artboard is {"id","name","size":[w,h],"x","y","background","post","nodes":[...]}; layers are exactly the scene nodes in guide(text), guide(image) and so on, rendered at t=0 (no animation needed). Size presets: {{presets}}.
Theme and assets are shared with the motion scenes: use tokens ($fg, $accent, $display…) and the brand stays in sync. A page can take its own tokens with "theme":{"detached":true,"tokens":{...}} (tokens it lacks still come from the project); "theme":"project" links it back.
Tools: thumbnail_list · thumbnail_create · thumbnail_get (outline; artboard + ids for full JSON) · thumbnail_apply · thumbnail_render · thumbnail_delete · thumbnail_variants · template_instantiate {thumbnail} · frame_extract · reference_add · reference_analyze · image_* · history {thumbnail} · export {thumbnail, artboards, format: youtube|jpg|png}.
thumbnail_apply ops: the scene ops (add, set, key, remove, move, duplicate, scene) on the call's "artboard" (default: the first) or an op's own "artboard"; plus artboard_add {id,name,size,x,y,background,copy_from}, artboard_set {id,…}, artboard_duplicate {id,as,name}, artboard_remove {id}, artboard_move {id,index}, thumbnail {name,theme}.
Start fast: template_list {kind:"thumbnail"} → template_instantiate {template, thumbnail, params} (layouts: face + words, before/after, big number, reaction, product, minimal); image params take an asset name (empty = a placeholder silhouette to swap later with thumbnail_apply set src).
Variants for A/B tests (YouTube Test & Compare takes up to 3): thumbnail_variants {thumbnail, artboard, variants:[{name, ops}]} or {auto:"color"|"zoom"|"background", count} — change ONE thing per variant (the words, the accent colour, the crop) so the test says what worked.
Pictures: frame_extract {video, best:3} picks the sharpest frames with the best faces (or times:[…]; or scene + times for a motion scene), and with thumbnail places one as a full-bleed background.
References: reference_add {thumbnail, source: YouTube URL | image} keeps a thumbnail the user likes; reference_analyze {asset} returns its palette, text, faces, focus and layout notes. Rebuild its structure with the user's own photos, theme and words — never copy someone else's artwork or text.
Thumbnail rules that hold up in the feed (always check with thumbnail_render feed:true; most viewers see it about 360 px wide):
- One focal point: a large face or object filling a third or more of the frame, cut out with a strong outline or glow if the background is busy.
- 3–5 words at most, very heavy display font, 110 px or more on a 1280x720 artboard; never repeat the video title word for word.
- High contrast: light text on dark or the reverse, plus one accent colour. Avoid thin strokes and small detail.
- Keep the bottom-right corner (about 20% x 15%) free of anything important: YouTube's timestamp badge covers it.
- Leave a margin of about 40 px; the feed rounds the corners.
Export {thumbnail, format:"youtube"} writes JPGs under YouTube's 2 MB limit to <project>/exports/<thumbnail>_<artboard>.jpg: 1280x720 for a 16:9 artboard, 720x1280 for a 9:16 Shorts cover, other shapes fitted inside with their own aspect (a square at 720x720). format jpg or png keeps the artboard's own size.

# AI pixels (image_status says what's available)
- image_remove_bg {layer} — on-device and free: cut a person/object out of a photo, then add effects.outline for the sticker look.
- image_select_subject {layer} — the subject's box in canvas px (place text beside it, or use it as an image_fill rect).
- If running inside Codex, prefer your native subscription `image_gen` tool (then prefer `asset_import` by path) or Alibaba Token Plan before calling paid `fal.ai` tools. Paid `fal.ai` calls (`image_generate`, `image_fill`, `image_expand`, `image_upscale`, `image_depth`, `model_generate`, `sound_generate`, `audio_transcribe`) require user confirmation in Arclight’s native dialog.
- `image_generate` (Alibaba Token Plan or fal.ai): no words in generated art unless requested; pass `transparent:true` for separate moving sprites/cut-outs. Pass `model` only when needed. Also available: `image_fill`, `image_expand`, `image_upscale` (paid fal.ai).
- All take scene, or thumbnail + artboard. Results are new assets plus normal layer edits (revertible via history).

# Layer effects (text, shape, symbol and image layers — in thumbnails and motion scenes alike)
- "blend": "multiply" | "screen" | "overlay" | "softLight" | "add" | "color" — mixes with everything below, background included.
- "clip": true — the layer only shows inside the layer directly below it (several clip layers in a row share that base).
- "mask": {"node":"shapeId","mode":"alpha"|"luma","invert":false} — show the layer only where another layer is; the mask layer isn't drawn.
- "effects": {"outline":{"color":"#FFF","width":12},"dropShadow":{"color":"#000","x":0,"y":12,"blur":24,"opacity":0.6},"glow":{"color":"$accent","radius":30,"intensity":1},"blur":0}
  Outline is the cut-out sticker look for people and objects on thumbnails; widths and blurs are in canvas px.
- "adjust": {"brightness":0,"contrast":1,"saturation":1,"hue":0,"temperature":0}
- Images: "fit":"cover"|"contain" with both width and height; "crop":[x,y,w,h] as fractions of the picture.
