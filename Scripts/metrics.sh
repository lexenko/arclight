#!/bin/zsh
# Code and app-size numbers tracked in docs/performance.md. Prints one "name value" pair per line.
#   Scripts/metrics.sh          code metrics, plus the app's size when dist/Arclight.app exists
#   Scripts/metrics.sh --audit  locate large files, long declarations and possible duplicates
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$#" -gt 0 ]]; then
  if [[ "$1" == --audit && "$#" -eq 1 ]]; then
    exec python3 Scripts/audit-swift.py
  fi
  print -u2 "Usage: Scripts/metrics.sh [--audit]"
  exit 2
fi

src=(${(f)"$(find Sources -name '*.swift')"})
all=$(cat $src | wc -l | tr -d ' ')
comments=$(cat $src | grep -cE '^\s*//' || true)
blank=$(cat $src | grep -cE '^\s*$' || true)
print "source_files ${#src}"
print "source_lines $all"
print "code_lines $((all - comments - blank))"
print "comment_lines $comments"
print "test_lines $(find Tests -name '*.swift' -exec cat {} + | wc -l | tr -d ' ')"
print "observed_document_views $(grep -rhE '@ObservedObject +(var|private var) +doc\b' Sources | wc -l | tr -d ' ')"
print "published_properties $(grep -rhE '@Published' Sources | wc -l | tr -d ' ')"
long=$(python3 Scripts/audit-swift.py --count)
print "functions_80_lines $long"
if [[ -d dist/Arclight.app ]]; then
  print "app_bytes $(du -sk dist/Arclight.app | cut -f1 | awk '{print $1 * 1024}')"
  print "binary_bytes $(stat -f %z dist/Arclight.app/Contents/MacOS/arclight)"
  print "zip_bytes $(ditto -c -k --keepParent dist/Arclight.app /dev/stdout | wc -c | tr -d ' ')"
fi
