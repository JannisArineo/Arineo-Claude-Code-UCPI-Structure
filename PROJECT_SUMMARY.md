# PROJECT_SUMMARY – Arineo Claude Code UCPI

## Project Overview

Dieses Repository ist die offizielle UCPI-Workspace-Struktur für den Arineo Development Bot (Claude Code).  
Es dient als gemeinsame Basis für alle UCPI-Mitarbeiter und definiert Arbeitsregeln, Bot-Verhalten und Projektstruktur.

## Current Status

- Grundstruktur aufgesetzt und produktionsbereit
- Beispielprojekt unter `Public-Arineo-Projects/example-project/` verfügbar
- UCPI-Regeln dokumentiert und aktiv

## Repository Structure

```
ArineoClaudeCodeUCPI/
├── CLAUDE.md                              # Bot-Verhalten, Arbeitsregeln, @-Imports der UCPI-Regeln
├── README.md                              # Onboarding für neue User
├── PROJECT_SUMMARY.md                     # Diese Datei – persistente Projektübersicht
├── UCPI Regeln/
│   ├── ArchitekturRegel.MD                # Ordnerstruktur, Repo-Targets, Trennungsregeln
│   └── GedächnisRegel.MD                  # Pflicht zu PROJECT_SUMMARY.md pro Projekt
├── Public-Arineo-Projects/
│   └── example-project/                   # TypeScript-Template für neue Arineo-Projekte
│       ├── src/index.ts
│       ├── unit-tests/index.test.ts
│       ├── package.json
│       ├── tsconfig.json
│       └── jest.config.js
├── UCPI WIKI/
│   └── SQL.md                             # Team-Wissensbasis (wird automatisch per @UCPI WIKI/ geladen)
└── Privat/                                # Persönliche Projekte – wird nicht gepusht (.gitignore)
    └── token-tracker-extension/           # VS Code Extension für Claude Token-Tracking
```

## Key Rules

- `Public-Arineo-Projects` → nur in die Arineo GitHub Organisation pushen
- `Privat` → nur in persönliche GitHub Repos pushen, niemals mischen
- Regeln gehören ausschließlich in `UCPI Regeln/`
- Ordnerstruktur ist fix – keine stillen Umbenennungen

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

## Recent Changes

- `Öffentliche-Arineo-Projekte` → `Public-Arineo-Projects` (Umlaut entfernt)
- `LiesMich.txt` → `README.md` (GitHub-kompatibles Format)
- `arineo-config-helper` entfernt, durch `example-project` Template ersetzt
- `ArchitekturRegel.MD` aktualisiert (Verweis auf gelöschte `configuration.txt` korrigiert)
- `UCPI WIKI/` angelegt + in CLAUDE.md als `@UCPI WIKI/` eingebunden (automatischer Import)
- PreToolUse Hook angepasst: schützt nur noch `UCPI Regeln/`, CLAUDE.md wieder editierbar
- `Privat/token-tracker-extension/` gebaut: VS Code Extension für lokales Claude Token-Tracking
  - Bugfix: Webview-JS Syntax-Fehler durch falsches `\'`-Escaping in Template-Literal
  - Gepusht nach: https://github.com/JannisArineo/claude-token-tracker (private)
- Globale Claude Hooks eingerichtet (`~/.claude/settings.json`): Stop, SubagentStop, PostToolUse
