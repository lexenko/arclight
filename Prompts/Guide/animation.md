# Animation
Any property can be: a constant, keyframes, or an expression.
  Keyframes: {"k":[[t,value],[t,value,"ease"]]} — t in layer-local seconds. The ease on a keyframe shapes the segment ARRIVING at it.
    Numbers, arrays and colours interpolate; other values hold. Objects (e.g. the camera) interpolate field by field.
  Easings: linear, hold, spring, in/out/inOut + Sine|Quad|Cubic|Quart|Quint|Expo|Circ|Back (e.g. "outExpo"), or [x1,y1,x2,y2] bezier.
  Expression: {"expr":"JS"} — t (layer s), T (scene s), d (scene duration); in repeater "instance" also i (index) and n (count).
    Helpers: ease(name,x), clamp, lerp, smoothstep(a,b,x), rand(seed) (0-1, deterministic), noise(x), wiggle(freq,amp,seed),
    lamp(t,on) (switch-on with flicker), pick(i,n,frac,seed) (rank among exactly round(n*frac) chosen copies, or -1),
    litCount(id), instanceCount(id), litFraction(id) (live stats of a repeater, for counters).
Good defaults: entrances 0.5-0.9 s with outExpo/outCubic, staggers 0.03-0.08 s, holds ≥ 1.5 s for reading.
