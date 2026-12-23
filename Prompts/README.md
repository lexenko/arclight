# Arclight prompt library

Edit the English source files here. SwiftPM copies these resources into a bundle for the CLI and app. Run tests and rebuild after editing. A running conversation may keep its initial instructions.

| Folder | Purpose |
| --- | --- |
| [Runtime](Runtime) | System message, provider capabilities, editor context and handoffs |
| [Skills](Skills) | Creative decisions and critique methods |
| [Guide](Guide) | Tool workflows, examples and scene syntax |
| [Studies](Studies) | Optional techniques and prompts for a blank project |
| [Review](Review) | Source inspection, independent readers, retry and hold messages |

A template can contain `{{name}}` slots. The caller supplies the values. Keep slot names intact. A value is inserted once, even when it contains braces. Project files and user text cannot select a template. Schemas, permissions, validation and generated summaries of live project data stay in Swift.
