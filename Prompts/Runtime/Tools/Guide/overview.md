# Arclight scene format
Units are pixels on the canvas (default 1920x1080; vertical projects are 1080x1920). Origin top-left, y down, rotation in degrees (clockwise).
Scene: {"id","duration","background","camera","fog","post","nodes":[...]} — layers draw in list order (later = on top).
Layer: flat JSON. Meta keys: id, type, parent (a group's id), name, in, out (scene seconds; layer-local time t starts at `in`).
Every other key is a property — see guide(<type>) for each type's properties. Types: {{nodeTypes}}.
Unknown or misspelled properties are rejected with a suggestion; put custom data in keys starting with "_".
Colours: "#RRGGBB", "#RRGGBBAA", [r,g,b,a] (0-1), names, or a theme token like "$fg"; "$fg@25" is that token's colour at 25% alpha (0-100). Tokens can hold any value (fonts, numbers).
3D layers (repeater, light, box, model, or "3d": true) render through the scene camera into a graded 3D layer; 2D layers overlay it, crisp. In 3D a solid layer hides what is behind it whatever the list order; layers on one plane (a label on a panel) draw in list order.
