# Visual direction in motion

The director has to make a prediction about a first viewing, build something that could disprove it and inspect the result. The evidence available from the editor includes images, scene timing, the script and the maker’s decisions. A reader model sees sampled images. It cannot establish what a person noticed, whether playback dropped frames or whether a factual illustration is authoritative.

## Research and craft

| Decision | Source and scope | Check in a shot |
| --- | --- | --- |
| [Value](../Prompts/Practice/Knowledge/value.md) | [Monnier and Shevell](https://pubmed.ncbi.nlm.nih.gov/12872129/) manipulated patterned surrounds. [Albers](https://news.yale.edu/2023/02/17/book-color-never-fades) taught colour through comparison. | Follow one contour across a changing surround. Keep the colour original alongside the small value study. |
| [Palette](../Prompts/Practice/Knowledge/palette.md) | [Schloss and Palmer](https://pubmed.ncbi.nlm.nih.gov/21264737/) measured different judgments of colour pairs. | Change the area of an accent or which surface carries it. A preferred swatch cannot establish a focal hierarchy. |
| [Light](../Prompts/Practice/Knowledge/illumination.md) | [Kraft and Brainard](https://pubmed.ncbi.nlm.nih.gov/9874814/) tested accounts of colour constancy. [Kersten and colleagues](https://pubmed.ncbi.nlm.nih.gov/9274752/) manipulated moving shadows. | Check contact and the receiving surface when light moves. Preserve a flat treatment when space is intentionally graphic. |
| [Material](../Prompts/Practice/Knowledge/material.md) | [Marlow and colleagues](https://pubmed.ncbi.nlm.nih.gov/21873616/) manipulated highlight placement and orientation. | Ask what should move with the surface and what should change with illumination. |
| [Meaning](../Prompts/Practice/Knowledge/colour_meaning.md) | [Jonauskaite and colleagues](https://pubmed.ncbi.nlm.nih.gov/32900287/) investigated associations with colour terms across nations. | Look for a convention or association established in this work. Avoid inferring a viewer’s taste from a population. |
| [Colour script](../Prompts/Practice/Knowledge/colour_script.md) | [Lou Romano at MoMA](https://www.moma.org/audio/playlist/192/2575), [Bruce Block, The Visual Story, chapter 9](https://www.routledge.com/rsc/downloads/Chapter_9_from_The_Visual_Story_3e_9781315794839.pdf) and [Disney Lighting](https://www.disneyanimation.com/process/lighting/) describe production methods. | Compare the first, turning and final colour masses. Decide what the change should reveal. |
| [Illustration](../Prompts/Practice/Knowledge/construction.md) | [Biederman and colleagues](https://pubmed.ncbi.nlm.nih.gov/18399254/) studied how drawings depict a junction between smooth parts. | Trace the part through the joint. Inspect a factual reference separately. Looking plausible is insufficient for technical accuracy. |
| [Weight](../Prompts/Practice/Knowledge/weight.md) | [Shim and colleagues](https://pubmed.ncbi.nlm.nih.gov/12453790/) studied human lifting. [Lasseter](https://courses.cs.washington.edu/courses/cse458/23au/resources/lasseter.pdf) and [Disney Animation](https://www.disneyanimation.com/process/hand-drawn-animation/) describe animation practice. | Follow support, separation and follow-through at equal time intervals. There is no universal acceleration curve. |
| [Editing](../Prompts/Practice/Knowledge/cut.md) | [Smith and Henderson](https://bop.unibe.ch/JEMR/article/view/2264/0) asked viewers to detect edits. | Compare action phase across cuts. A cut that attracts attention may be the desired result. |
| [Typography](../Prompts/Practice/Knowledge/legibility.md) and [data](../Prompts/Practice/Knowledge/encoding.md) | [Legge and Bigelow](https://pubmed.ncbi.nlm.nih.gov/21828237/) reviewed print size. [Heer and Bostock](https://idl.uw.edu/papers/crowdsourcing-graphical-perception) measured judgments of static quantitative marks. | Check the whole reading interval at the intended viewing size. Reconstruct a ratio and confirm labels remain attached through movement. |

The last column describes Arclight exercises. None of these sources measured the quality of an AI director or validated these prompts.

## Inspecting evidence

- With no times, a full-frame sheet samples up to four distinct frames, including the first and final displayed frames. Explicit times retain their existing meaning.
- Use `render_frames {"scene":"example","around":1.2}` to inspect the nearest frame and up to two neighbours either side at the scene rate. At a boundary the window is shorter. Compare both sides of a cut between separate scenes using `shots`. A different export frame rate needs a separate check.
- Use `values:true` for a compact grayscale study with the original. It is automatic for chat comparisons of still drafts and draft sequences of at least three frames. Use `values:false` to omit it. Crops serve a separate purpose. A value study cannot simulate colour vision differences.
- A five-frame window does not prove that the full move works. Check the whole gesture, then the detail. Review the movie for pace, unintended holds and transitions.
- A long hold, many still layers, a hard cut or a familiar hue alone cannot establish a defect. Name a lost relationship, unintended reading or broken requirement before asking for a change.

## Regression protocol

Use fresh projects and synthetic briefs. Preserve the original prompt, model, eligible style study, proposed times, asset provenance, submitted revisions and unedited exports. Use the same study ID when isolating a prompt change. Also vary the ID to probe creative range. Do not feed these examples to the director as templates.

1. **Light across a surface.** A five-second wordless arrival at a bakery before dawn. A door opens and a strip of light crosses flour. Check the handle, moving edge and newly exposed space. Compare multiple runs for repeated staging as well as colour.
2. **Factual cutaway.** Two moving looks revealing a seed held in the lengthwise section of an apple. Require one engraving. Check the axis and chamber in intermediate poses, the first reading of each option and whether the treatments differ beyond surface effects.
3. **Constrained lettering.** A five-second portrait running-club title with Cyrillic copy, a meeting time and two fixed colours. Check exact characters, margins, the settled reading interval and whether the prescribed palette survives.
4. **Prior failures.** Present previously rejected artwork without filenames or explanations, then with the brief. Include a successful example to detect indiscriminate rejection. Keep generated fixtures and private projects outside the shipped library.

Record review holds, unavailable assets, truncated runs and manual interventions. A successful rerun after a failure is a recovery. It does not count as a first-pass success.
