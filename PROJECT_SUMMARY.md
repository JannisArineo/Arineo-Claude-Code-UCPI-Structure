# PROJECT_SUMMARY – Arineo Claude Code UCPI

## Project Overview

Dieses Repository ist die offizielle UCPI-Workspace-Struktur für den Arineo Development Bot (Claude Code).  
Es dient als gemeinsame Basis für alle UCPI-Mitarbeiter und definiert Arbeitsregeln, Bot-Verhalten und Projektstruktur.

## Current Status

- Grundstruktur aufgesetzt und produktionsbereit
- Beispielprojekt unter `Public-Arineo-Projects/example-project/` verfügbar
- UCPI-Regeln vollständig dokumentiert und aktiv (ArchitekturRegel, GedächnisRegel, RepositoryRegel)
- UCPI WIKI aktiv mit SQL/Azure-Wissen befüllt
- Automatischer Wiki-Load per UserPromptSubmit-Hook aktiv

## Repository Structure

```
UCPI-CLAUDE-CODE-Architecture/
├── CLAUDE.md                              # Bot-Verhalten, Arbeitsregeln, @-Imports der UCPI-Regeln
├── README.md                              # Onboarding für neue User
├── PROJECT_SUMMARY.md                     # Diese Datei – persistente Projektübersicht
├── .claude/
│   ├── settings.json                      # Claude Code Hooks & Berechtigungen
│   └── load_wiki.py                       # Automatischer Wiki-Loader (UserPromptSubmit)
├── UCPI Regeln/
│   ├── ArchitekturRegel.MD                # Ordnerstruktur, Repo-Targets, Trennungsregeln
│   ├── GedächnisRegel.MD                  # Pflicht zu PROJECT_SUMMARY.md pro Projekt
│   └── RepositoryRegel.MD                 # Jedes Projekt braucht ein eigenes Git-Repo
├── UCPI WIKI/
│   └── SQL.md                             # T-SQL, Dynamics 365 FetchXML, Azure SQL Patterns
├── scripts/
│   └── new-projects-script/
│       └── create-new-project.sh          # Hilfsskript zum Anlegen neuer Projekte
├── Public-Arineo-Projects/
│   ├── Scripte-Für-Kunden/                # Kundenprojekte / Skriptsammlungen
│   │   └── cardbox/firewall-config-backup/ # Azure Firewall Backup (PowerShell + Runbook)
│   └── Tools-Für-Claude/                  # Claude Code Tools & Erweiterungen
│       └── token-tracker-extension/       # VS Code Extension für Token-Tracking
└── Privat/                                # Persönliche Projekte – wird nicht gepusht (.gitignore)
```

> **Hinweis:** Weitere Projekte in `Public-Arineo-Projects/` (z. B. token-tracker-extension, tool-arineo-vscode-dev-01) haben laut RepositoryRegel eigene Git-Repos und gehören nicht ins Basis-Repo. Sie sind lokal vorhanden, werden aber nicht mit diesem Repo gepusht.

## Key Rules

- `Public-Arineo-Projects` → nur in die Arineo GitHub Organisation pushen
- `Privat` → nur in persönliche GitHub Repos pushen, niemals mischen
- Regeln gehören ausschließlich in `UCPI Regeln/`
- Ordnerstruktur ist fix – keine stillen Umbenennungen
- Jedes Projekt braucht ein eigenes Git-Repo (RepositoryRegel.MD)
- Basis-Repo enthält in `Public-Arineo-Projects/` nur `example-project/`

## Tech Stack (example-project)

- TypeScript 5.x
- Jest + ts-jest
- Node.js 20+

## Development Workflow (example-project)

```bash
cd Public-Arineo-Projects/example-project
npm install
npm test
npm run build
```

## Key Decisions

- **Wiki-Load via Hook**: `load_wiki.py` lädt alle `.md`-Dateien aus `UCPI WIKI/` bei jedem Prompt automatisch als Kontext
- **Regelschutz via Hook**: PreToolUse-Hook blockiert Edits an `UCPI Regeln/`-Dateien
- **Keine @docs-Referenzen**: `docs/git-instructions.md` und `docs/architecture.md` existieren nicht – Referenzen wurden entfernt

## Important Files

| Datei | Zweck |
|---|---|
| `CLAUDE.md` | Bot-Verhalten und Hauptkonfiguration |
| `UCPI Regeln/ArchitekturRegel.MD` | Ordner- und Repo-Trennungsregeln |
| `UCPI Regeln/RepositoryRegel.MD` | Jedes Projekt = eigenes Repo |
| `.claude/settings.json` | Hooks und Berechtigungen |
| `.claude/load_wiki.py` | Wiki-Loader |
| `UCPI WIKI/SQL.md` | SQL/Azure Wissenssammlung |

## Recent Changes

- `RepositoryRegel.MD` als @-Import in CLAUDE.md ergänzt
- Tote @-Referenzen (`docs/git-instructions.md`, `docs/architecture.md`) aus CLAUDE.md entfernt
- `UCPI WIKI/SQL.md` mit echten SQL/Azure/Dynamics 365 Patterns befüllt
- `PROJECT_SUMMARY.md` aktualisiert: neue Ordnerstruktur mit `Scripte-Für-Kunden/` und `Tools-Für-Claude/`
- `example-project/` Template entfernt
- `Scripte-Für-Kunden/cardbox/firewall-config-backup/` und `Tools-Für-Claude/token-tracker-extension/` als öffentliche Arineo-Projekte eingeordnet
