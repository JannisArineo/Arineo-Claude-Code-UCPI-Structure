import json
import os
import glob
import sys

# UserPromptSubmit hooks receive JSON on stdin - must consume it
try:
    input_data = json.load(sys.stdin)
except Exception:
    input_data = {}

wiki_dir = os.path.join(os.getcwd(), "UCPI WIKI")
files = sorted(glob.glob(os.path.join(wiki_dir, "*.md")))

if not files:
    sys.exit(0)

parts = []
for f in files:
    with open(f, encoding="utf-8") as fh:
        parts.append(f"## {os.path.basename(f)}\n{fh.read()}")

context = "UCPI WIKI (automatisch geladen):\n\n" + "\n\n---\n\n".join(parts)
print(json.dumps({
    "hookSpecificOutput": {
        "hookEventName": "UserPromptSubmit",
        "additionalContext": context
    }
}))
