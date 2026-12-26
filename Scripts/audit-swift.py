"""Locate large Swift declarations and repeated runs worth reviewing. No build required."""

import argparse
import itertools
import re
import subprocess
from collections import defaultdict
from pathlib import Path


# An opening brace may follow a multiline signature. Braces in strings, comments
# and closures make counting them in the original text unreliable.
DECL = re.compile(r"^[ \t]*\((?:func_decl|constructor_decl|accessor_decl)\b.*", re.MULTILINE)
SPAN = re.compile(r'range=\[(.+?\.swift):(\d+):\d+ - line:(\d+):\d+\].*?"(.*?)"')


def long_declarations(paths):
    for offset in range(0, len(paths), 24):
        batch = paths[offset : offset + 24]
        args = ["swiftc", "-frontend", "-dump-parse"]
        for path in batch:
            args.extend(["-primary-file", path])
        result = subprocess.run(args, capture_output=True, text=True)
        if result.returncode:
            raise SystemExit(result.stderr.strip() or "Swift could not parse the sources.")
        # Older frontends write the dump to the diagnostic stream.
        dump = result.stdout if '(source_file "' in result.stdout else result.stderr
        if dump.count('(source_file "') != len(batch):
            raise SystemExit("Swift did not report all primary files. Check the toolchain and -dump-parse output.")
        for declaration in DECL.findall(dump):
            if " implicit " in declaration.split("range=", 1)[0]:
                continue
            match = SPAN.search(declaration)
            if not match:
                raise SystemExit(f"Unexpected Swift declaration format in {batch[0]} batch\n{declaration[:200]}")
            path, start, end, name = match.groups()
            length = int(end) - int(start) + 1
            if length >= 80:
                yield length, f"{path}:{start}", name


def repeated_runs(sources, minimum=6):
    """Match literal lines, excluding indentation, blank lines, // comments and punctuation alone."""
    windows = defaultdict(list)
    code = {}
    for path, lines in sources.items():
        items = [
            (number, line.strip())
            for number, line in enumerate(lines, 1)
            if not line.lstrip().startswith("//") and re.search(r"\w", line)
        ]
        code[path] = [line for _, line in items]
        for i in range(len(items) - minimum + 1):
            window = tuple(code[path][i : i + minimum])
            windows[window].append((path, i, items[i][0]))

    # Extend the start of each matching pair once. Group identical runs with
    # three or more sites instead of reporting every possible pair.
    matches = defaultdict(set)
    for sites in windows.values():
        if len(sites) < 2:
            continue
        for (p, i, line), (q, j, other) in itertools.combinations(sites, 2):
            a, b = code[p], code[q]
            if i and j and a[i - 1] == b[j - 1]:
                continue
            size = minimum
            while i + size < len(a) and j + size < len(b) and a[i + size] == b[j + size]:
                size += 1
            if p == q and i + size > j:
                continue
            matches[tuple(a[i : i + size])].update((f"{p}:{line}", f"{q}:{other}"))
    for run, sites in matches.items():
        yield len(run), *sorted(sites, key=location_key)


def location_key(location):
    path, _, line = location.rpartition(":")
    return path, int(line)


def report(title, rows):
    print(f"\n{title} ({len(rows)})")
    for length, *details in sorted(rows, key=lambda row: (-row[0], row[1:])):
        print(f"{length:4}", *details[:2])
        for extra in details[2:]:
            print("    ", extra)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--count", action="store_true", help="print just the long declaration count for metrics.sh")
    args = parser.parse_args()
    paths = sorted(Path("Sources").rglob("*.swift"))
    if not paths:
        raise SystemExit("No Swift sources found. Run from the repository root.")
    declarations = list(long_declarations(paths))
    if args.count:
        print(len(declarations))
        return
    sources = {path: path.read_text(encoding="utf-8").splitlines() for path in paths}
    sizes = [(len(lines), path) for path, lines in sources.items()]
    print(f"{len(paths)} Swift files in Sources, {sum(n for n, _ in sizes)} lines")
    report("Files over 300 lines", [(n, path) for n, path in sizes if n > 300])
    report("Functions, initializers and accessors of 80+ lines", declarations)
    report("Possible duplicates with 6+ matching code lines", list(repeated_runs(sources)))


if __name__ == "__main__":
    main()
