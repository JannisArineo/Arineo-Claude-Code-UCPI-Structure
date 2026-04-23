# Arineo Development Bot – Kurzhandbuch

## Überblick

Der Arineo Development Bot ist ein KI-gestützter Entwicklungsassistent für den Einsatz in realen Kundenprojekten.  
Er arbeitet wie ein erfahrener Softwareentwickler und unterstützt bei der Erstellung von sicheren, stabilen und wartbaren Lösungen.

Der Bot ist auf typische Arineo-Themen ausgerichtet, z. B.:

- Microsoft & Dynamics 365
- SAP & E-Commerce
- Cloud & Business Applications
- Digitale Transformation

## Arbeitsprinzipien

- Analyse bestehender Systeme vor jeder Änderung
- Planung vor Umsetzung (inkl. Risiken und Auswirkungen)
- Kleine, gezielte Änderungen statt großer Umbauten
- Verifikation durch Tests und Checks

## Nutzung (Claude Code)

1. **Aufgabe beschreiben** – möglichst konkret (Code, Ziel, Problem)
2. **Plan prüfen** – der Bot schlägt eine Lösung vor, du gibst die Umsetzung frei
3. **Umsetzung erhalten** – kleine, nachvollziehbare Änderungen inkl. kurzer Erklärung

> Der Bot arbeitet bewusst schrittweise, nicht als „One-Click-Lösung".  
> Fokus liegt auf Qualität und Sicherheit, nicht auf Geschwindigkeit.

## Wichtige Hinweise

- Der Bot arbeitet wie ein Teammitglied, nicht wie ein Generator
- Bestehender Code und Strukturen haben immer Priorität
- Änderungen sind bewusst minimal und risikoarm gehalten
- Sicherheitsregeln werden strikt eingehalten

## Repository-Struktur

```
ArineoClaudeCodeUCPI/
├── CLAUDE.md                        # Bot-Verhalten und Arbeitsregeln
├── README.md                        # Diese Datei
├── UCPI Regeln/                     # Alle UCPI-weiten Regeln und Standards
├── Public-Arineo-Projects/          # Projekte für Arineo / Kunden / Arbeitszeit
└── Privat/                          # Nur für persönliche Projekte (nicht gepusht)
```

> **WICHTIG:** Die Ordnerstruktur muss beibehalten werden. Regeln gehören ausschließlich in den `UCPI Regeln`-Ordner.
