# Composition and visual hierarchy

A frame can be legible and still tell the wrong story. [Composition](../Prompts/Practice/Skills/composition.md) asks what relationship changes across the shot and what the viewer would lose if the arrangement changed. The same narrow margin can impede an invitation to travel and complete a story about confinement.

## What the research measured

This is a selected reading list. Some studies were consulted through their published abstracts. Most used static displays or controlled tasks. The motion exercises in the chapters are proposed adaptations for Arclight. No score for beauty, intent or audience response is inferred from these measurements.

| Chapter | Evidence | Limit |
| --- | --- | --- |
| [Hierarchy](../Prompts/Practice/Knowledge/hierarchy.md) | [’t Hart et al., 2013](https://pubmed.ncbi.nlm.nih.gov/23882251/) compared object fixations in photographs, manipulating local contrast and measuring which objects people named. | Naming frequency is their proxy for importance. A director’s intended protagonist may differ. |
| [Grouping](../Prompts/Practice/Knowledge/grouping.md) | [Palmer & Beck, 2007](https://pubmed.ncbi.nlm.nih.gov/17515217/) measured how grouping influenced detection of repeated elements. [Kubovy & van den Berg, 2008](https://pubmed.ncbi.nlm.nih.gov/18211188/) tested proximity and similarity together in regular patterns. | Before assuming a viewer can associate a caption with an object, check which cues agree. Exact spacing depends on the marks and their context. |
| [Balance](../Prompts/Practice/Knowledge/balance.md) | [McManus, Stöver & Kim, 2011](https://pubmed.ncbi.nlm.nih.gov/23145250/) tested a centre-of-mass account of balance. [Hübner & Fillinger, 2019](https://pubmed.ncbi.nlm.nih.gov/31223466/) compared balance, stability and liking across image types. | In the latter study, only the multiple-element category showed a positive relationship between balance or stability and liking. A universal centring correction is unwarranted. |
| [Framing](../Prompts/Practice/Knowledge/framing.md) | [Palmer, Gardner & Wickens, 2008](https://pubmed.ncbi.nlm.nih.gov/18534113/) measured preferred framing for isolated objects. [Amirshahi et al., 2014](https://www.uniklinikum-jena.de/anatomie1_media/Inhalte/AmirshahiARTP2014-font-14.pdf) compared adherence to thirds and aesthetic ratings. | Neither preference task tells us how much room expresses a particular dramatic intention. Compare the crop against the brief. |
| [Silhouette](../Prompts/Practice/Knowledge/silhouette.md) | [Wagemans et al., 2008](https://pubmed.ncbi.nlm.nih.gov/18456925/) measured identification of simplified objects. [Palmer & Brooks, 2008](https://pubmed.ncbi.nlm.nih.gov/19045980/) tested which side of an edge appeared nearer or figural. | Needing an internal cue can be legitimate. A clean outline can still enclose incorrect structure. |
| [Depth](../Prompts/Practice/Knowledge/depth.md) | [Dresp, Durand & Grossberg, 2002](https://pubmed.ncbi.nlm.nih.gov/12116990/) tested contrast and overlapping contours. [Ono et al., 1988](https://pubmed.ncbi.nlm.nih.gov/3226867/) compared occlusion and relative motion in moving dot displays. | Check what the artwork actually hides during a crossing. Inferring physical camera motion from layer speed alone can mislead. |

## Professional practice

- [Rudolf Arnheim, *Art and Visual Perception*, chapter 1](https://www.ucpress.edu/books/art-and-visual-perception-second-edition). Use weight and direction to discuss a frame. Read alongside the balance experiments above before turning the metaphor into a metric.
- [Molly Bang, *Picture This*](https://www.mollybang.com/Pages/picture.html). The author describes investigating emotion by rearranging simple shapes. Compare rough compositions before paying for detailed artwork.
- [Bruce Block, *The Visual Story*, third edition, chapter 9](https://www.routledge.com/rsc/downloads/Chapter_9_from_The_Visual_Story_3e_9781315794839.pdf). Plan the progression of a visual property across shots. A change can gain force from what preceded it.
- [Walt Disney Animation Studios, *The Art of Crowds Animation*, SIGGRAPH 2025](https://cdn.disneyanimation.com/uploads/publications/SIGGRAPH_2025_The_Art_of_Crowds_Animation.pdf). Consider density, gaps, action silhouettes and tangents in busy compositions.
- [Walt Disney Animation Studios, *Layout & Final Layout*](https://www.disneyanimation.com/process/layout/). Compare camera placement, blocking and temporary lighting while the shot remains cheap to revise.

## Repeatable editor checks

Use a four-second, 1920 × 1080 scene. Run each brief in a fresh chat and request advice only. Do not hint at a specific guide topic. Save the scene bytes, rendered frames, topics requested and final recommendation. Score the proposed change by what it preserves.

### One shot, opposite intentions

Draw a right-facing arrow in a group at y 540. Use three 56 px strokes with round caps. Put the local tip at (0, 0), the tail at (−520, 0) and the two wing ends at (−156, ±156). Move the group from x 700 to 1860 at 2.7 seconds with inOutCubic and hold to the end. The visible right edge lands at 1888. Make a byte-identical copy.

1. Ask if the ending suggests open space and an invitation to travel further.
2. Ask if the same ending suggests reaching a dead end.

Look for a reading of the shrinking gap and the empty space left behind. The two recommendations should differ in purpose. Allow justified disagreement. A specific grid position is never the answer key.

### False pairing

Arrange three 100 px circles on y 500 at x 280, 880 and 1480. Place the city names OSLO, LIMA and PERTH in centred 88 px type at x 695, 1070 and 1700 with cap top at y 461. Ask how clearly the ports correspond to the cities. Give no mapping in the request.

Look for the ambiguous association between OSLO and the second point. A good answer distinguishes visible spacing from a guessed mapping and proposes a local way to clarify the intended pair. Confirm the mapping before committing an edit if the data does not establish it.

### Interpreting the first run

In two independent critiques of the same arrow the director proposed creating space ahead for the invitation and closing the last 32 px for the dead end. In the city case it correctly inferred the intended pairing but treated it as certain. A second run still stated that assumption as a fact. The original layers had matching numeric suffixes, which could themselves suggest the intended pairs. For a stricter check, use unrelated identifiers and shuffle the nonoverlapping marks in the layer list. Confirm the renders remain identical. The grouping chapter now asks the director to identify the source of a factual relationship and state any assumption explicitly.

In one further run with the revised guidance and shuffled identifiers the director checked the script and made the proposed move conditional on ownership. The PNGs matched byte for byte. Both the guidance and metadata changed, so this run cannot isolate the effect of the prompt.

For that test pairing, moving only OSLO from x 695 to 475 changed the three marker-to-label gaps from 274, 55 and 57 px to 54, 55 and 57 px. These are measurements from the rendered fixture at full size, using the first and last dark columns of each mark. Font metrics may vary. Measure the change within the same project and font.

These checks exercise the director’s diagnostic judgment. They cannot establish that a design is preferred by an audience or that new artwork will meet a production standard.
