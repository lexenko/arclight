# Symbols for repeater items and symbol layers ({"symbol":"pack/name"})
{{packs}}
Projects can add packs in symbols/*.json: {"pack":"brand","symbols":[{"id":"logo","name":"Logo","path":"<svg path d>","rim":"<optional highlight path>"}]}
Inline paths belong in repeater items, e.g. "items":[{"path":"M0 0 L50 100 L100 0 Z","height":100}]. These stand on the floor. For a centred 2D layer, use symbol_save then reference the result with "type":"symbol", "symbol":"brand/logo". Shape and symbol layers do not accept a path field.

# Making your own artwork
symbol_save {"pack":"brand","id":"logo","path":"<svg path d>"} — vector shapes (logos, icons, pictograms): crisp at any size, filled with theme colours, usable as a symbol layer or in repeaters. Prefer this for flat graphics.
asset_write {"name":"badge.png","svg":"<svg …>…</svg>","width":1200} or {"name":"photo.jpg","base64":"…"} — SVG is rasterised to PNG. Use for controlled graphics and patterns. For complex illustration follow guide(art_direction).
For hand-built textures and parametric detail, see guide("marks") for repeat formulas in inline SVG.
asset_import {"path":"/abs/file.png"} copies an existing file on this Mac.
