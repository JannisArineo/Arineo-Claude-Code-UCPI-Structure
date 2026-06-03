#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "=== Arineo Tools – Setup ==="
echo ""

cd "$REPO_DIR"

echo "-> Installiere Abhaengigkeiten"
npm install --silent

echo "-> Kompiliere TypeScript"
npm run compile

echo "-> Baue VS Code Extension"
npx --yes @vscode/vsce package --no-dependencies --out arineo-tools.vsix 2>/dev/null

echo "-> Installiere Extension"
code --install-extension arineo-tools.vsix
rm -f arineo-tools.vsix

echo ""
echo "Setup abgeschlossen."
echo "Bitte VS Code neu laden: Ctrl+Shift+P -> 'Developer: Reload Window'"
