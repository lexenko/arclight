Place the repeater on the floor with x/y/z (y = floor height, larger = lower on screen) and look at it with the scene camera,
e.g. camera {"position":[960,-50,-400],"target":[1060,830,1500]} for a floor at y=830.
Exact share lit, in a cascade that speeds up:
  "instance":{"lit":{"expr":"var r = pick(i, n, 0.45, 7); if (r < 0) return 0; return lamp(t, 1.85 + 1.5*Math.sqrt((r+1)/Math.round(n*0.45)));"}}
Floors, light pools, cones, contact shadows and the ambient wash are all optional looks — add only what the style needs.
