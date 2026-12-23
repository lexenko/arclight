# Drawing repeated marks
In asset_write's inline svg, put <repeat count="90">…</repeat> around SVG marks. Within it, {formula} inserts a number. i = 0…n-1, n = count, t = i/(n-1) from 0 to 1. Use decimal numbers, + - * /, parentheses, pi, sin(x) and cos(x) in radians, sqrt(x), abs(x), floor(x), rand(x) deterministic 0…1. Reuse the same argument for correlated marks. Vary length, spacing and direction with form and light.
<repeat count="56"><path d="M{10+3*i} 80 q{8*t} {-40+12*rand(i)} 2 -50 l2 50Z"/></repeat>
<repeat count="90"><circle cx="{300*rand(i)}" cy="{120*rand(i+99)}" r="{0.3+1.2*t}"/></repeat>
Place groups, transforms and clipping outside repeats. Multiple repeats are fine. No nesting. Up to 4096 copies and 2 MB expanded per SVG. Use separate assets for independently moving parts.
