# Data in motion

State the comparison and units. Choose a stable scale. Show the reference baseline and readable scale ticks when an axis carries values. Verify the final frame at viewing size, including the smallest difference and the largest jump. When length encodes magnitude keep a common zero baseline. Carry identity through the change with position, shape or direct labels as allowed. Check that the comparison survives without colour.

Count the actual marks and verify labels against supplied values. Distinguish a total from a rate. If events repeat, show the reset. Reveal a change of scale before using it. Leave a settled interval where the viewer can compare both endpoints. If an earlier value must be recalled, consult guide("cognitive_load").

Set the reading order with a strong title, an aligned label column, quiet ticks and tabular values. Reserve room beyond the longest mark. Interrupt grid lines behind the numbers. Place an annotation close to the difference it explains and reveal them together. Let viewers read the finding before the final comparison hold.

For bars, grow length from zero along the measured axis with fixed thickness. Stagger using each rectangle's in-point. Bring in its value as it settles. Make a styled root rect and a plain text layer per row. Give both their cross-axis positions. One scene_apply op writes the centers, extents and exact labels together, preserving styling. Use grow in local seconds (omit for static) and labelGap for optional outward label placement.

{"op":"bars","zero":320,"end":1320,"maximum":100,"decimals":1,"suffix":"%","grow":0.7,"labelGap":16,"rows":[{"bar":"west","label":"westValue","value":27.5}]}

Before delivery, run layout_check with bars copied from the brief and scale, using from for the start of the settled interval. Use vertical:true for columns with zero and end in screen y. Check the scale labels, units and all category names against the source in render_frames.

{"scene":"survey","brand":true,"bars":{"zero":320,"end":1320,"maximum":100,"decimals":1,"suffix":"%","from":4,"rows":[{"bar":"west","label":"westValue","value":27.5}]}}

Use "encoding" to test geometry, interpolated values and units.
