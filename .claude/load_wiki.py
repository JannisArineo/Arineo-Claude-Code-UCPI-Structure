import glob
import json
import os
import re
import sys

# UserPromptSubmit hooks receive JSON on stdin - must consume it
try:
    json.load(sys.stdin)
except Exception:
    pass

WIKI_DIR = "UCPI WIKI"
HEADING = re.compile(r"^(#{1,3})\s+(.+?)\s*#*$")
FENCE = re.compile(r"^\s*(```|~~~)")


def headings(path):
    """Ueberschriften bis Ebene 3 sammeln, Code-Bloecke ueberspringen."""
    result = []
    in_fence = False
    with open(path, encoding="utf-8") as fh:
        for line in fh:
            if FENCE.match(line):
                in_fence = not in_fence
                continue
            if in_fence:
                continue
            m = HEADING.match(line)
            if m:
                result.append((len(m.group(1)), m.group(2)))
    return result


files = sorted(glob.glob(os.path.join(os.getcwd(), WIKI_DIR, "**", "*.md"), recursive=True))
if not files:
    sys.exit(0)

lines = [
    "UCPI WIKI - Index (nur Ueberschriften).",
    "Wenn du Wissen aus einer dieser Dateien brauchst, lies sie gezielt nach:",
    '  cat "UCPI WIKI/<datei>.md"',
    "",
]

for path in files:
    rel = os.path.relpath(path, os.getcwd()).replace(os.sep, "/")
    size_kb = os.path.getsize(path) / 1024
    lines.append('%s (%.1f KB)' % (rel, size_kb))
    for level, title in headings(path):
        lines.append("  " * level + title)
    lines.append("")

print(json.dumps({
    "hookSpecificOutput": {
        "hookEventName": "UserPromptSubmit",
        "additionalContext": "\n".join(lines),
    }
}))
