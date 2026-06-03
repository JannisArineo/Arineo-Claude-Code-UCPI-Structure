#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
TRACKER_DIR="$HOME/token-tracker"
HOOKS_DIR="$REPO_DIR/hooks"
CLAUDE_SETTINGS="$HOME/.claude/settings.json"

echo "=== Claude Token Tracker – Setup ==="
echo ""

# 1. Hook-Skripte kopieren
echo "-> Kopiere Hook-Skripte nach $TRACKER_DIR"
mkdir -p "$TRACKER_DIR"
cp "$HOOKS_DIR/hook.py"      "$TRACKER_DIR/hook.py"
cp "$HOOKS_DIR/tool-hook.py" "$TRACKER_DIR/tool-hook.py"
chmod +x "$TRACKER_DIR/hook.py" "$TRACKER_DIR/tool-hook.py"

# 2. Log-Dateien anlegen (nur wenn noch nicht vorhanden)
[ -f "$TRACKER_DIR/token-log.json" ] || echo '[]' > "$TRACKER_DIR/token-log.json"
[ -f "$TRACKER_DIR/tool-log.json"  ] || echo '[]' > "$TRACKER_DIR/tool-log.json"
echo "   $TRACKER_DIR/ bereit"

# 3. ~/.claude/settings.json – Hooks eintragen (merge, nicht ueberschreiben)
echo "-> Konfiguriere $CLAUDE_SETTINGS"
python3 - <<PYEOF
import json, os

settings_path = os.path.expanduser('~/.claude/settings.json')
home = os.path.expanduser('~')

new_hooks = {
    "Stop": [{
        "hooks": [{"type": "command", "command": f"python3 {home}/token-tracker/hook.py", "shell": "bash"}]
    }],
    "SubagentStop": [{
        "hooks": [{"type": "command", "command": f"python3 {home}/token-tracker/hook.py", "shell": "bash"}]
    }],
    "PostToolUse": [{
        "hooks": [{"type": "command", "command": f"python3 {home}/token-tracker/tool-hook.py", "shell": "bash"}]
    }],
}

try:
    with open(settings_path, encoding='utf-8') as f:
        settings = json.load(f)
except FileNotFoundError:
    settings = {}
except json.JSONDecodeError:
    print("   Warnung: settings.json unlesbar – wird neu angelegt")
    settings = {}

if 'hooks' not in settings:
    settings['hooks'] = {}

for event, config in new_hooks.items():
    if event not in settings['hooks']:
        settings['hooks'][event] = config
        print(f"   + {event} Hook hinzugefuegt")
    else:
        print(f"   = {event} Hook bereits vorhanden (unveraendert)")

os.makedirs(os.path.dirname(settings_path), exist_ok=True)
with open(settings_path, 'w', encoding='utf-8') as f:
    json.dump(settings, f, indent=2, ensure_ascii=False)
    f.write('\n')
PYEOF

# 4. VSIX bauen und installieren
echo "-> Baue VS Code Extension"
cd "$REPO_DIR"
npm install --silent
npx --yes @vscode/vsce package --no-dependencies --out claude-token-tracker.vsix 2>/dev/null
echo "-> Installiere Extension"
code --install-extension claude-token-tracker.vsix
rm -f claude-token-tracker.vsix

echo ""
echo "Setup abgeschlossen."
echo "Bitte VS Code neu laden: Ctrl+Shift+P -> 'Developer: Reload Window'"
