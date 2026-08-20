#!/usr/bin/env bash
# ══════════════════════════════════════════════════════════════════════════════
# Arineo – Kollegen-Setup
# Installiert alle Tools, VS Code Extensions, Git Hooks und Claude Workflows.
# Ausführen: bash scripts/setup-colleague.sh
# ══════════════════════════════════════════════════════════════════════════════
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BOLD='\033[1m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

ok()   { echo -e "${GREEN}✅ $1${NC}"; }
warn() { echo -e "${YELLOW}⚠️  $1${NC}"; }
err()  { echo -e "${RED}❌ $1${NC}"; }
info() { echo -e "   $1"; }

echo ""
echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"
echo -e "${BOLD}  Arineo Claude Code – Kollegen Setup${NC}"
echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"
echo ""

ERRORS=0

# ── Voraussetzungen prüfen ────────────────────────────────────────────────────
echo -e "${BOLD}[1/4] Voraussetzungen${NC}"

if command -v code &>/dev/null; then
  ok "VS Code CLI (code) vorhanden"
else
  warn "VS Code CLI nicht gefunden — Extensions werden übersprungen"
  warn "Lösung: In VS Code: Ctrl+Shift+P → 'Shell Command: Install code'"
  CODE_MISSING=true
fi
CODE_MISSING="${CODE_MISSING:-false}"

if command -v node &>/dev/null && command -v npm &>/dev/null; then
  ok "Node.js $(node --version) / npm $(npm --version)"
else
  err "Node.js fehlt — bitte installieren: https://nodejs.org"
  ERRORS=$((ERRORS + 1))
fi

if command -v python3 &>/dev/null; then
  ok "Python3 $(python3 --version 2>&1 | cut -d' ' -f2)"
else
  warn "Python3 fehlt — Token Tracker Hooks werden ohne Python installiert"
fi

echo ""

# ── VS Code Extensions installieren ──────────────────────────────────────────
echo -e "${BOLD}[2/4] VS Code Extensions${NC}"

if [ "$CODE_MISSING" = "true" ]; then
  warn "VS Code CLI fehlt — Extensions übersprungen"
else

  # Arineo Tools Extension
  echo "-> Arineo Tools Extension..."
  if bash "$REPO_ROOT/Public-Arineo-Projects/Tools-Für-Claude/tool-arineo-vscode-dev-01/setup.sh" 2>&1 | grep -v "^$"; then
    ok "Arineo Tools Extension installiert"
  else
    err "Arineo Tools Extension fehlgeschlagen"
    ERRORS=$((ERRORS + 1))
  fi

  echo ""

  # Token Tracker Extension
  echo "-> Claude Token Tracker Extension..."
  if bash "$REPO_ROOT/Public-Arineo-Projects/Tools-Für-Claude/token-tracker-extension/setup.sh" 2>&1 | grep -v "^$"; then
    ok "Token Tracker Extension installiert"
  else
    err "Token Tracker Extension fehlgeschlagen"
    ERRORS=$((ERRORS + 1))
  fi

fi

echo ""

# ── Git Hook installieren ─────────────────────────────────────────────────────
echo -e "${BOLD}[3/4] Git Hooks${NC}"

GIT_HOOKS_DIR="$REPO_ROOT/.git/hooks"

if [ -d "$GIT_HOOKS_DIR" ]; then
  # Pre-push Hook
  cp "$REPO_ROOT/scripts/hooks/pre-push" "$GIT_HOOKS_DIR/pre-push"
  chmod +x "$GIT_HOOKS_DIR/pre-push"
  ok "pre-push Hook installiert"
  info "Läuft automatisch bei jedem 'git push'"
  info "Überspringen (Notfall): git push --no-verify"

  # Pre-commit Hook (INDEX-Pflicht für LLM Brain)
  cp "$REPO_ROOT/scripts/hooks/pre-commit" "$GIT_HOOKS_DIR/pre-commit"
  chmod +x "$GIT_HOOKS_DIR/pre-commit"
  ok "pre-commit Hook installiert"
  info "Blockiert Commits an LLM Brain/UCPI WIKI oder LLM Brain/Second Brain ohne INDEX.md-Update"
  info "Überspringen (Notfall): git commit --no-verify"
else
  err "Kein .git Verzeichnis gefunden — bitte im Repo-Root ausführen"
  ERRORS=$((ERRORS + 1))
fi

echo ""

# ── Claude Workflows kopieren ─────────────────────────────────────────────────
echo -e "${BOLD}[4/4] Claude Workflows${NC}"

CLAUDE_WORKFLOWS_DIR="$HOME/.claude/workflows"
REPO_WORKFLOWS_DIR="$REPO_ROOT/.claude/workflows"

if [ -d "$REPO_WORKFLOWS_DIR" ]; then
  mkdir -p "$CLAUDE_WORKFLOWS_DIR"

  for workflow in "$REPO_WORKFLOWS_DIR"/*.js; do
    [ -f "$workflow" ] || continue
    name="$(basename "$workflow")"
    cp "$workflow" "$CLAUDE_WORKFLOWS_DIR/$name"
    ok "Workflow installiert: $name"
  done

  info "Workflows in Claude Code aufrufbar über: /workflows"
else
  warn "Kein .claude/workflows Ordner im Repo gefunden"
fi

# .claude/settings.json – load_wiki Hook eintragen
CLAUDE_SETTINGS="$HOME/.claude/settings.json"
if [ -f "$REPO_ROOT/.claude/load_wiki.py" ]; then
  echo ""
  echo "-> Claude Settings (Wiki-Hook)..."
  python3 - <<PYEOF
import json, os

settings_path = os.path.expanduser('~/.claude/settings.json')
repo_root = '${REPO_ROOT}'

new_hook = {
    "hooks": [{
        "type": "command",
        "command": f"python {repo_root}/.claude/load_wiki.py",
        "shell": "bash"
    }]
}

try:
    with open(settings_path, encoding='utf-8') as f:
        settings = json.load(f)
except FileNotFoundError:
    settings = {}
except json.JSONDecodeError:
    settings = {}

settings.setdefault('hooks', {}).setdefault('UserPromptSubmit', [])

already = any(
    any(repo_root in h.get('command', '') for h in entry.get('hooks', []))
    for entry in settings['hooks']['UserPromptSubmit']
)

if not already:
    settings['hooks']['UserPromptSubmit'].append(new_hook)
    print('   + Wiki-Hook eingetragen')
else:
    print('   = Wiki-Hook bereits vorhanden')

os.makedirs(os.path.dirname(settings_path), exist_ok=True)
with open(settings_path, 'w', encoding='utf-8') as f:
    json.dump(settings, f, indent=2, ensure_ascii=False)
    f.write('\n')
PYEOF
  ok "Claude Settings aktualisiert"
fi

# ── Ergebnis ──────────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"

if [ "$ERRORS" -eq 0 ]; then
  echo -e "${GREEN}${BOLD}  Setup abgeschlossen ✅${NC}"
else
  echo -e "${RED}${BOLD}  Setup abgeschlossen mit $ERRORS Fehler(n) ❌${NC}"
fi

echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"
echo ""
echo "Nächste Schritte:"
echo "  1. VS Code neu laden: Ctrl+Shift+P → 'Developer: Reload Window'"
echo "  2. In Claude Code: /workflows → 'pre-pr-review' vor jedem PR"
echo "  3. git push funktioniert ab jetzt mit automatischem Review"
echo ""
