# Claude Code Konfiguration – Wie du Prompts & Regeln hinzufügst

Dieses Dokument erklärt, wo die Konfigurationsdateien für Claude Code liegen und wie du eigene Prompts und Regeln einpflegst.

---

## 1. CLAUDE.md – Projekt-Instruktionen

**Pfad:** `C:\Users\User\Desktop\Projects\CLAUDE.md`

Diese Datei wird von Claude Code bei jeder Session automatisch gelesen und gilt für alles unterhalb von `C:\Users\User\Desktop\Projects\`.

### Was reingehört:
- Persönlichkeit und Tonalität von Claude
- Projektspezifische Regeln (z. B. bevorzugte Sprache, Code-Style)
- Verhaltensregeln (was Claude tun/nicht tun soll)
- Workflow-Vorgaben

### Wie du Prompts hinzufügst:
1. Datei öffnen: `C:\Users\User\Desktop\Projects\CLAUDE.md`
2. Abschnitt wählen oder neuen erstellen (z. B. `## Arineo Projekte`)
3. Regel im Markdown-Format reinschreiben
4. Speichern – gilt sofort bei der nächsten Claude-Session

### Beispiel-Eintrag:
```markdown
## Arineo Projekte

- Alle Arineo-Projekte landen in `Arineo Claude Code UCPI/Öffentliche Arineo Projekte/` oder `Arineo Claude Code UCPI/Privat/`
- Commit-Messages auf Deutsch
- Kein TypeScript, nur JavaScript
```

---

## 2. MEMORY.md – Persistentes Gedächtnis

**Pfad:** `C:\Users\User\.claude\projects\c--Users-User-Desktop-Projects\memory\MEMORY.md`

Diese Datei ist der Index des Auto-Memory-Systems. Claude schreibt hier automatisch rein, was er sich über dich, deine Projekte und deine Präferenzen merken soll.

### Struktur:
`MEMORY.md` ist nur ein Index. Die eigentlichen Inhalte liegen als separate `.md`-Dateien im selben Ordner:
```
C:\Users\User\.claude\projects\c--Users-User-Desktop-Projects\memory\
├── MEMORY.md               ← Index (Übersicht aller Einträge)
├── user_profile.md         ← Dein Profil
├── feedback_tdd.md         ← Gespeichertes Feedback
├── project_overview.md     ← Projektübersicht
└── ...
```

### Wie du Einträge hinzufügst:

**Option A – Claude direkt bitten:**
Sag Claude einfach: *"Merk dir, dass [X]"* – er schreibt die Memory-Datei selbst.

**Option B – Manuell:**
1. Neue Datei anlegen in `C:\Users\User\.claude\projects\c--Users-User-Desktop-Projects\memory\`
   z. B. `arineo_context.md`
2. Frontmatter + Inhalt schreiben:
```markdown
---
name: Arineo Kontext
description: Regeln und Kontext für Arineo-Projekte
type: project
---

Arineo-Projekte werden unter UCPI strukturiert.
Öffentliche Projekte → Öffentliche Arineo Projekte/
Interne Projekte → Privat/
```
3. Eintrag in `MEMORY.md` ergänzen:
```markdown
- [Arineo Kontext](arineo_context.md) — Regeln und Kontext für Arineo-Projekte
```

---

## 3. Wo landen neue Projekte?

| Projekttyp | Zielordner |
|---|---|
| Interne / private Projekte | `Arineo Claude Code UCPI/Privat/` |
| Öffentliche Arineo-Projekte | `Arineo Claude Code UCPI/Öffentliche Arineo Projekte/` |

---

## 4. Repo-Inhalt (was hier getrackt wird)

Dieses Repo (`Arineo Claude Code UCPI Structure`) enthält **nur:**
- Diese Dokumentation
- Die Ordnerstruktur (via `.gitkeep`)
- Konfigurationshinweise

**Niemals** eingecheckt werden:
- Projektdateien in `Privat/` oder `Öffentliche Arineo Projekte/`
- `.env` Dateien
- Secrets oder Credentials
