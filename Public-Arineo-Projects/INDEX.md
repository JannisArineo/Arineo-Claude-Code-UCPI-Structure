# Public-Arineo-Projects – Index

Zentraler Einstiegspunkt in `Public-Arineo-Projects/`. Listet alle Projekte mit **einem Satz** Zweck und Status, keine vollständige Doku – Details stehen in der jeweiligen `PROJECT_SUMMARY.md` bzw. `README.md` des Projekts.

**Für AI-Assistenten:** Diese Datei immer lesen, um zu wissen, welche Arineo-Projekte im Repo existieren. Details erst bei Bedarf im jeweiligen Projektordner nachlesen.

**Pflicht bei neuem/entferntem Projekt:** Wer ein Projekt unter `Public-Arineo-Projects/` anlegt, umbenennt oder entfernt, muss diesen Index im selben Commit aktualisieren.

---

## Scripte-Für-Kunden/

Kundenspezifische Skripte und Automationen.

- **CBP/blob-storage-migration-check** – Prüfskript zur Blob-Storage-Migration für den Kunden CBP.
- **cardbox/firewall-config-backup** – Backup/Restore von Firewall-Konfigurationen für den Kunden cardbox.
- **shopapotheke/shop-apotheke-hybrid-lab** – Hybrid-Lab-Doku/Setup für den Kunden Shop Apotheke.
- **shopapotheke/workday-entra-sso** – Workday-Entra-ID-SSO-Automatisierung für den Kunden Shop Apotheke.

## Tools-Für-Claude/

Interne Tools zur Unterstützung der Arbeit mit Claude Code / Codex.

- **token-tracker-extension** – VS Code Extension zum lokalen Tracking von Token-Nutzung (Claude Code & Codex CLI).
- **tool-arineo-vscode-dev-01** – VS Code Extension mit Sidebar-Buttons für häufige Arineo-Aktionen.

## azure-update-status-report/

Öffentliches PowerShell-Projekt zur rein lesenden Auswertung des Update-Status von Azure-VMs und Azure-Arc-Servern (Azure Update Manager / Resource Graph). Status: Erstversion implementiert, produktiver Test gegen echtes Abonnement steht noch aus.

## tool-ari-arineo-infrastructure-discovery-weu-test-01/

Skript für eine Infrastruktur-Inventur beim Kunden per lesenden GET-Befehlen.
