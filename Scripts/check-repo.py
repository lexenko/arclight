"""Quick checks on editor controls and tracked files, without building Arclight. Run from the repo root."""

import json
import re
import subprocess
from pathlib import Path


def reject(pattern, message, *paths):
    result = subprocess.run(["git", "grep", "-nIE", pattern, "--", *paths])
    if result.returncode == 1:  # git grep found no matches
        return
    result.check_returncode()
    raise SystemExit(message)


reject(r"^(<<<<<<< |=======$|>>>>>>> )", "Resolve merge conflicts.")
reject(
    r"\.segmented([^[:alnum:]_]|$)|SegmentedPickerStyle|NSSegmentedControl\(",
    "Use AnimatedTabs or tabPill for editor tabs.",
    "Sources/ArclightEditor/*.swift",
)

# Button and TextField receive app defaults at ThemedRoot. Controls with
# platform chrome use the shared editor components instead. Accessibility
# representations are never drawn, and right-click submenus belong to macOS.
control_replacements = {
    "Picker": "ThemedPicker or AnimatedTabs",
    "Menu": "ThemedMenu",
    "Toggle": "ThemedCheckbox or ThemedSwitch",
    "Slider": "ThemedSlider",
    "Stepper": "StepperField",
    "ColorPicker": "ColorSwatch and ColorPanelBridge",
    "DisclosureGroup": "DisclosureButton or ClipDisclosure",
    "GroupBox": "the shared editor section controls",
    "BorderedButtonStyle": "PillButtonStyle",
    "BorderedProminentButtonStyle": "PillButtonStyle(primary: true)",
    "RoundedBorderTextFieldStyle": "ThemedTextField",
}
for control in (
    "NSButton", "NSPopUpButton", "NSComboBox", "NSSlider", "NSSwitch", "NSStepper",
    "NSTextField", "NSSecureTextField", "NSSearchField", "NSColorWell", "NSSegmentedControl",
    "NSDatePicker", "DatePicker", "MultiDatePicker", "NSBox", "NSLevelIndicator",
):
    control_replacements[control] = "a themed editor control"

# Skip strings and comments before tracking closure boundaries. Match full
# type names (including SwiftUI.Picker and Picker.init), not suffixes.
swift_controls = re.compile(
    r'//[^\n]*|/\*.*?\*/|""".*?"""|"(?:\\.|[^"\\])*"'
    r'|\.(?P<scope>accessibilityRepresentation|contextMenu)\s*\{'
    r'|[{}]|\b(?P<control>' + '|'.join(control_replacements) + r')\b(?=\s*(?:\(|<|\.\s*init\b))'
    r'|\b(?P<builder>Menu|DisclosureGroup|GroupBox)\b(?=\s*\{)'
    r'|\.(?P<style>buttonStyle|textFieldStyle)\s*\(\s*\.'
    r'(?:bordered(?:Prominent)?|borderless|glass(?:Prominent)?|roundedBorder|automatic)\b',
    re.DOTALL,
)


def stock_controls(source):
    scopes = [None]
    for token in swift_controls.finditer(source):
        if token["scope"] or token[0] == "{":
            scopes.append(token["scope"] or scopes[-1])
        elif token[0] == "}" and len(scopes) > 1:
            scopes.pop()
        elif token.lastgroup:
            name = token["control"] or token["builder"] or token["style"]
            if scopes[-1] == "accessibilityRepresentation" or (scopes[-1] == "contextMenu" and name == "Menu"):
                continue
            line = source.count("\n", 0, token.start()) + 1
            yield line, name, control_replacements.get(name, "the shared editor style")


problems = []
for path in sorted(Path("Sources/ArclightEditor").rglob("*.swift")):
    for line, name, replacement in stock_controls(path.read_text(encoding="utf-8")):
        problems.append(f"{path}:{line}: {name} draws platform controls. Use {replacement}.")
if problems:
    raise SystemExit("\n".join(problems))

tracked = subprocess.check_output(["git", "ls-files", "-z"], text=True)
files = {path for path in tracked.split("\0") if path and Path(path).is_file()}
documents = {}
for path in sorted(files):
    if path.endswith(".json") or path == ".swift-format":
        try:
            documents[path] = json.loads(Path(path).read_text(encoding="utf-8"))
        except ValueError as error:
            raise SystemExit(f"{path}: {error}") from error


def references(value):
    if isinstance(value, dict):
        for key, child in value.items():
            if key == "src" and isinstance(child, str):
                yield child
            else:
                yield from references(child)
    elif isinstance(value, list):
        for child in value:
            yield from references(child)


examples = {
    path.split("/")[1] for path in files
    if path.startswith("Examples/") and path.split("/")[1].endswith(".arclight")
}
if not examples:
    raise SystemExit("No example projects found.")
for name in sorted(examples):
    base = f"Examples/{name}"
    scenes = documents.get(f"{base}/project.json", {}).get("scenes")
    if not isinstance(scenes, list) or not scenes or len(set(scenes)) != len(scenes):
        raise SystemExit(f"{base}/project.json: expected a nonempty list of unique scene IDs")
    for scene_id in scenes:
        path = f"{base}/scenes/{scene_id}.json"
        scene = documents.get(path)
        if not scene or scene.get("id") != scene_id:
            raise SystemExit(f"{path}: missing scene or mismatched ID")
        for src in references(scene):
            if f"{base}/assets/{src}" not in files:
                raise SystemExit(f"{path}: missing asset {src}")

for library, prefix in [("Foley", "foley-"), ("Instruments", "")]:
    base = f"Prompts/Practice/Library/{library}"
    catalog = f"{base}/catalog.json"
    entries = documents.get(catalog, [])
    ids = {entry["id"] for entry in entries}
    if not ids or len(ids) != len(entries):
        raise SystemExit(f"{catalog}: expected a nonempty catalog with unique IDs")
    for key in sorted(ids):
        if f"{base}/{key.removeprefix(prefix)}.wav" not in files:
            raise SystemExit(f"{catalog}: missing recording for {key}")

print(f"Checked {len(documents)} JSON files, {len(examples)} examples and both sound catalogs.")
