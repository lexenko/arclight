"""Exercise the structural report on small, temporary Swift source trees."""

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


AUDIT = Path(__file__).resolve().parents[1] / "audit-swift.py"


class SwiftAuditTests(unittest.TestCase):
    def audit(self, sources, *options):
        with tempfile.TemporaryDirectory() as directory:
            folder = Path(directory) / "Sources"
            folder.mkdir()
            for name, source in sources.items():
                (folder / name).write_text(source, encoding="utf-8")
            return subprocess.run(
                [sys.executable, AUDIT, *options], cwd=directory, capture_output=True, text=True
            )

    def test_multiline_signatures_and_property_bodies_at_the_threshold(self):
        def block(header, length):
            padding = "    // }\n" * (length - len(header.splitlines()) - 2)
            return header + "\n" + padding + '    _ = "{ //"\n}\n'

        source = (
            "struct Example {\n"
            + block("init() {", 80)
            + block("func short() {", 79)
            + block("func long(\n    _ value: Int\n) {", 80)
            + block("var property: Void {", 80)
            + "}\n"
        )
        files = {"With spaces.swift": source}
        result = self.audit(files)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("321 Sources/With spaces.swift", result.stdout)
        self.assertIn(":2 init()", result.stdout)
        self.assertIn(":161 long(_:)", result.stdout)
        self.assertIn(":241 property", result.stdout)
        self.assertNotIn("short()", result.stdout)
        self.assertEqual(self.audit(files, "--count").stdout.strip(), "3")

    def test_one_extended_run_across_three_files(self):
        files = {}
        for index in range(3):
            body = "".join(f"// {index}\n" + " " * index + f"let value{n} = {n}\n" for n in range(8))
            files[f"{index}.swift"] = f"func example{index}() {{\n{body}}}\n"
        result = self.audit(files)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("6+ matching code lines (1)", result.stdout)
        self.assertIn("8 Sources/0.swift:3", result.stdout)
        for name in files:
            self.assertEqual(result.stdout.count(f"{name}:3"), 1)

    def test_missing_or_invalid_sources_do_not_report_a_clean_tree(self):
        self.assertNotEqual(self.audit({}).returncode, 0)
        self.assertNotEqual(self.audit({"Broken.swift": "func broken( {"}).returncode, 0)


if __name__ == "__main__":
    unittest.main()
