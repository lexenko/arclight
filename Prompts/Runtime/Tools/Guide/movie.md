## Movie timing

A movie uses an image layer. At normal timing, source seconds = scene seconds minus layer `in`. To start at source second 1 when scene time reaches 3, set `in:2` and give the layer a parent group with `in:3` to hide the earlier second. Keyframes on that child are also source-relative. Movie layers play at original speed. The audio `rate` field applies only to audio. Check the separately placed sound against the new picture timing.

For a push, overlap both layers in one scene. With width 320, key the outgoing centre from 160 to -160 and the incoming centre from 480 to 160 over the same 1.2 seconds. If the incoming layer has `in:-1`, use local keys at 1 and 2.2 for a push starting at scene zero. Match easing. Joined scenes cut at their boundaries.
