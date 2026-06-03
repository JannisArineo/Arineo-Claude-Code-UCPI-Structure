#!/usr/bin/env bash
# Lokales LLM Setup: Ollama + Qwen2.5-Coder + Continue.dev
# Einmal ausfuehren — laeuft auf Linux / WSL2 mit NVIDIA GPU
set -euo pipefail

echo "=== Arineo Local LLM Setup ==="
echo ""

# ── 1. Ollama installieren ────────────────────────────────────────────────────
if command -v ollama &>/dev/null; then
  echo "-> Ollama bereits installiert: $(ollama --version)"
else
  echo "-> Installiere Ollama"
  curl -fsSL https://ollama.com/install.sh | sudo sh
  echo "   Ollama installiert"
fi

# ── 2. Ollama-Dienst starten (falls nicht aktiv) ──────────────────────────────
if ! pgrep -x ollama &>/dev/null; then
  echo "-> Starte Ollama-Dienst"
  ollama serve &>/dev/null &
  sleep 3
fi

# ── 3. Modelle pullen ─────────────────────────────────────────────────────────
echo "-> Pulle Qwen2.5-Coder 32B  (Haupt-Chat/Agent-Modell, ~20 GB)"
ollama pull qwen2.5-coder:32b

echo "-> Pulle Qwen2.5-Coder 7B   (Autocomplete, schnell, ~5 GB)"
ollama pull qwen2.5-coder:7b

# ── 4. Continue.dev VS Code Extension installieren ───────────────────────────
echo "-> Installiere Continue.dev VS Code Extension"
code --install-extension Continue.continue

# ── 5. Continue.dev konfigurieren ────────────────────────────────────────────
CONTINUE_CONFIG="$HOME/.continue/config.yaml"
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ -f "$CONTINUE_CONFIG" ]; then
  echo "-> Continue.dev config bereits vorhanden — wird gesichert"
  cp "$CONTINUE_CONFIG" "${CONTINUE_CONFIG}.backup"
fi

echo "-> Schreibe Continue.dev config"
mkdir -p "$HOME/.continue"
cp "$REPO_DIR/continue-config.yaml" "$CONTINUE_CONFIG"

# ── 6. Ollama als Systemdienst einrichten (optional, WSL) ────────────────────
if grep -qi microsoft /proc/version 2>/dev/null; then
  echo ""
  echo "   WSL erkannt: Ollama startet nicht automatisch beim System-Start."
  echo "   Trage folgenden Alias in deine ~/.bashrc oder ~/.zshrc ein:"
  echo "   alias ollama-start='ollama serve &>/dev/null &'"
fi

echo ""
echo "Setup abgeschlossen."
echo ""
echo "Naechste Schritte:"
echo "  1. VS Code neu laden: Ctrl+Shift+P -> 'Developer: Reload Window'"
echo "  2. Continue.dev oeffnen: Ctrl+L (Chat) oder Ctrl+I (Edit)"
echo "  3. Modell oben links auswaehlen: 'Qwen2.5-Coder 32B'"
