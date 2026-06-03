# tool-arineo-vscode-dev-01

VS Code Extension mit Sidebar-Buttons für häufige Arineo-Aktionen.

## Features

| Button | Aktion |
|---|---|
| Neues Projekt anlegen | Startet `new-project.sh` im integrierten Terminal |
| Master → Dev | Pullt Remote-Master und merged in Dev |
| Branch pushen | Pusht den aktuellen Branch zu origin |
| Custom Scripts | Eigene Scripts als konfigurierbare Buttons |

## Setup

### Voraussetzungen
- Node.js ≥ 18 ([nodejs.org](https://nodejs.org))
- VS Code ≥ 1.85

### Installation & lokales Testen

```bash
npm install
npm run compile
```

Dann in VS Code: `F5` → öffnet Extension Development Host mit der Sidebar.

## Custom Scripts konfigurieren

In `.vscode/settings.json` des Workspaces:

```json
{
  "arineo-tools.customScripts": [
    {
      "name": "Tests ausführen",
      "script": "npm test",
      "description": "Alle Tests starten"
    },
    {
      "name": "Deploy Staging",
      "script": "bash scripts/deploy-staging.sh",
      "description": "Auf Staging deployen"
    }
  ]
}
```

## Pfad zu new-project.sh

Wird automatisch im Workspace-Ordner unter `scripts/new-project.sh` gesucht.  
Manuell konfigurierbar:

```json
{
  "arineo-tools.newProjectScriptPath": "/pfad/zu/new-project.sh"
}
```
