Count-up: "text":"{v}%", "value":{"k":[[0,0],[1.5,45,"outExpo"]]}, "tabular":true.
Check delivery size in layout_check. Use minSize for all type or typeRules:[{"ids":["intro","ending"],"minSize":54,"maxLines":2,"sameSize":true}] for recurring headings. For longer copy, fit related layers together with scene_refit and guide("ops").
Entrances: the generic one (fade + slide up by word, outExpo, 0.05 s stagger) reads as auto-generated. Use it rarely, never on every text, and pick a treatment for what the words do:
  Hard cut on a beat: no reveal; set "in" on the beat. Swap a word in place with two layers cut at the same time.
  Punch: "reveal":{"by":"word","stagger":0.12,"duration":0.35,"ease":"outBack","from":{"opacity":1,"scale":1.6}} (no fade: the word is there at once, just too big).
  Crisp line wipe: "reveal":{"by":"line","mask":true,"duration":0.5,"ease":"outQuart","from":{"opacity":1,"y":<size>}} (opacity 1, so the mask does the work and the edge stays sharp).
  Typewriter: "reveal":{"by":"char","stagger":0.045,"duration":0.01,"from":{"opacity":0}}.
  Scatter into place: "reveal":{"by":"char","order":"random","stagger":0.02,"duration":0.6,"ease":"spring","from":{"opacity":1,"x":-40,"y":30,"rotation":-25}}.
  Tracking squeeze: no reveal; key "tracking" from wide to tight (e.g. 60 → 0 over 1.2 s, outCubic) while the layer holds.
  Wipe by a shape: a moving rect as the text's "mask" {"node":"wipe"} (the mask itself is not drawn; duplicate it as a visible coloured bar to lead the edge).
  Focus pull: key effects.blur 20 → 0 with opacity at 1, ideally while the camera moves.
  Pushed in: an object hits or slides past and the text reacts (key x with a spring timed to the contact).
Mix speeds: fast arrival, slow drift afterwards (a small x or scale key over the hold) so text never freezes dead. Exits matter too: key the layer out, push it off with the next element, or let the camera pass it.
