# Arineo Claude Code – Onboarding

Willkommen im Arineo Claude Code Workspace.  
Diese Anleitung richtet deinen Rechner in ~5 Minuten komplett ein.

---

## Voraussetzungen

| Tool | Mindestversion | Prüfen |
|---|---|---|
| [Claude Code](https://claude.ai/code) | aktuell | `claude --version` |
| [VS Code](https://code.visualstudio.com) | 1.85+ | `code --version` |
| [Node.js](https://nodejs.org) | 18+ | `node --version` |
| [Git](https://git-scm.com) | 2.x | `git --version` |
| Python 3 | 3.9+ | `python3 --version` |

VS Code CLI aktivieren (falls `code` nicht im Terminal funktioniert):  
**Ctrl+Shift+P** → `Shell Command: Install 'code' command in PATH`

---

## Setup (ein Befehl)

Repo klonen und Setup starten:

```bash
git clone https://github.com/arineo-gmbh/UCPI-CLAUDE-CODE-Architecture.git
cd UCPI-CLAUDE-CODE-Architecture
bash scripts/setup-colleague.sh
```

Danach VS Code neu laden: **Ctrl+Shift+P** → `Developer: Reload Window`

Das war's.

---

## Was installiert wird

### VS Code Extensions

| Extension | Funktion |
|---|---|
| **Arineo Tools** | Sidebar mit Git-Workflows, Neues Projekt, Custom Scripts |
| **Claude Token Tracker** | Zeigt Claude-Tokenverbrauch pro Session |

### Git Hooks (automatisch aktiv nach Setup)

| Hook | Wann | Was passiert |
|---|---|---|
| `pre-push` | Bei jedem `git push` | Secrets-Scan, TypeScript-Check, Commit-Message-Prüfung |

Direkt pushen auf `main`/`master` wird blockiert — immer Feature-Branch + PR nutzen.  
Hook überspringen (nur im Notfall): `git push --no-verify`

### Claude Code Workflows

| Workflow | Aufruf | Funktion |
|---|---|---|
| `pre-pr-review` | In Claude Code: `/workflows` | Vollständiger AI-Review vor jedem PR |

---

## Tägliche Arbeit

### Neues Feature entwickeln

```bash
git checkout -b feat/mein-feature
# ... Änderungen machen ...
git add .
git commit -m "feat: kurze Beschreibung was und warum"
git push  # ← pre-push Hook läuft automatisch
```

### Vor jedem Pull Request

In Claude Code den AI-Review starten:

1. **Ctrl+Shift+P** → `Claude: Open` (oder Claude Code Sidebar öffnen)
2. Eingeben: `/workflows`
3. `pre-pr-review` auswählen und starten

Der Review prüft:
- Code-Qualität, Breaking Changes, fehlende Tests
- Sicherheit (Secrets, SQL Injection, XSS)
- Commit-Messages und Dokumentation
- Generiert automatisch einen PR-Beschreibungs-Entwurf

### Neues Projekt anlegen

In der **Arineo Tools Sidebar** (linke Leiste) → **Neues Projekt anlegen**  
Oder direkt: `bash scripts/new-projects-script/create-new-project.sh`

---

## Projekt-Struktur

```
UCPI-CLAUDE-CODE-Architecture/
├── Public-Arineo-Projects/          # Kundenprojekte & interne Tools
│   ├── Tools-Für-Claude/            # VS Code Extensions
│   │   ├── tool-arineo-vscode-dev-01/   # Arineo Tools Extension
│   │   └── token-tracker-extension/     # Token Tracker Extension
│   └── Scripte-Für-Kunden/          # Kundenspezifische Scripts
├── scripts/
│   ├── setup-colleague.sh           # Dieses Setup-Script
│   ├── hooks/                       # Git Hooks (versioniert)
│   └── new-projects-script/         # Projekt-Generator
├── .claude/
│   ├── workflows/                   # Claude Code Workflows
│   │   └── pre-pr-review.js         # PR Review Workflow
│   └── settings.json                # Claude Code Konfiguration
├── UCPI Regeln/                     # Arbeitsregeln (nicht ändern)
├── UCPI WIKI/                       # Wissensbasis
└── CLAUDE.md                        # Claude Code Haupt-Konfiguration
```

---

## Troubleshooting

**`code: command not found`**  
→ VS Code CLI installieren: Ctrl+Shift+P → `Shell Command: Install 'code' command in PATH`

**Extension erscheint nicht in VS Code**  
→ VS Code neu laden: Ctrl+Shift+P → `Developer: Reload Window`

**pre-push Hook läuft nicht**  
→ Prüfen: `ls -la .git/hooks/pre-push` — muss ausführbar sein  
→ Fix: `chmod +x .git/hooks/pre-push`

**Setup erneut ausführen**  
→ `bash scripts/setup-colleague.sh` ist idempotent — kann beliebig oft ausgeführt werden

---

## Fragen

Jannis Degen — jannis.degen@arineo.com
