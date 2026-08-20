---
date: 2026-08-20
tags: [setup, vscode, git, claude-code, onboarding]
---

# VS Code, Git & Claude Code einrichten

Diese Anleitung führt durch die vollständige Einrichtung der Entwicklungsumgebung bei Arineo.

**Voraussetzung:** WSL ist bereits installiert → [Install WSL.md](../../allgemeine-Doc/Install%20WSL.md)

---

## Schritt 1 — VS Code installieren

VS Code im **Unternehmensportal** suchen und installieren.
Alternativ: [code.visualstudio.com](https://code.visualstudio.com) → Download for Windows.

Nach der Installation VS Code einmal starten, damit es vollständig eingerichtet wird.

---

## Schritt 2 — Git installieren

Git im **Unternehmensportal** suchen und installieren.
Alternativ: [git-scm.com](https://git-scm.com) → Download for Windows.

Standardeinstellungen im Installer beibehalten.

---

## Schritt 3 — WSL einrichten

WSL-Anleitung befolgen: [Install WSL.md](../../allgemeine-Doc/Install%20WSL.md)

Danach VS Code mit WSL verbinden: **Ctrl+Shift+P** → `WSL: Connect to WSL`

---

## Schritt 4 — GitHub-Konto verbinden

Im WSL-Terminal Git einmalig konfigurieren:

```bash
git config --global user.name "Vorname Nachname"
git config --global user.email "vorname.nachname@arineo.com"
```

SSH-Key für GitHub generieren:

```bash
ssh-keygen -t ed25519 -C "vorname.nachname@arineo.com"
cat ~/.ssh/id_ed25519.pub
```

Den angezeigten Key in GitHub hinterlegen:
**github.com** → Profilbild → Settings → SSH and GPG keys → New SSH key

---

## Schritt 5 — Repository klonen

```bash
git clone git@github.com:arineo-gmbh/UCPI-CLAUDE-CODE-Architecture.git
cd UCPI-CLAUDE-CODE-Architecture
```

---

## Schritt 6 — Claude Code installieren

In VS Code: **Ctrl+Shift+X** → `Claude Code` suchen → Installieren
Alternativ im WSL-Terminal:

```bash
npm install -g @anthropic-ai/claude-code
```

Mit dem Arineo-Account in Claude Code anmelden wenn das Extension-Fenster erscheint.

---

## Schritt 7 — Setup-Script ausführen

Das Script installiert alle Arineo Tools, Extensions, Git Hooks und Claude Workflows automatisch:

```bash
bash scripts/setup-colleague.sh
```

Danach VS Code neu laden: **Ctrl+Shift+P** → `Developer: Reload Window`

---

## Schritt 8 — Claude Code anweisen

Claude Code öffnen und eingeben:

> Befolge die ONBOARDING.md

Claude richtet den restlichen Workspace ein und erklärt die wichtigsten Projekte.

---

## Fertig

Die Umgebung ist eingerichtet. Weitere Details zur täglichen Arbeit und den verfügbaren Tools in der [ONBOARDING.md](../../ONBOARDING.md).
