# PROJECT_SUMMARY – Azure Update Status Report

## Project Overview

Öffentliches UCPI-/Arineo-PowerShell-Projekt zur zentralen, rein lesenden Auswertung des Update-Status von Azure-VMs und Azure-Arc-fähigen Servern.

## Current Status

- Erstversion implementiert
- Azure-Resource-Graph-Abfrage für Azure Update Manager vorhanden
- Tabellen-, Objekt-, CSV-, JSON- und HTML-Ausgabe vorhanden
- Produktiver Test gegen ein echtes Azure-Abonnement steht noch aus
- Statische Prüfung ohne Befund; der PowerShell-Parser-Test konnte mangels installierter PowerShell-Laufzeit in der aktuellen WSL-Umgebung noch nicht ausgeführt werden

## Architecture and Data Flow

1. Das Skript verwendet einen vorhandenen, interaktiven oder Managed-Identity-Azure-Kontext.
2. Es ermittelt den Abfragebereich aus expliziten oder zugänglichen Abonnements.
3. Azure-VMs und Arc-Server aus `Resources` werden mit den neuesten Ergebnissen aus `patchassessmentresources` verbunden.
4. Ergebnisse werden gefiltert, klassifiziert und lokal ausgegeben oder exportiert.

Das Skript führt keine Patchbewertung aus und installiert keine Updates.

## Tech Stack

- Windows PowerShell 5.1 oder PowerShell 7
- `Az.Accounts`
- `Az.ResourceGraph`
- Azure Update Manager / Azure Resource Graph

## Important Files

- `Get-AzureUpdateStatus.ps1`: Hauptskript
- `Get-AzureUpdateManagerCostCoverage.ps1`: separate technische Schätzung der Update-Manager-Kostenabdeckung
- `Invoke-AzureUpdateMaintenance.ps1`: Detailreport und kontrollierte Patchinstallation ohne automatischen Neustart
- `Test-Project.ps1`: lokale Syntax- und Strukturprüfung
- `README.md`: Voraussetzungen, Beispiele und Betriebsinformationen

## Development Workflow

```powershell
./Test-Project.ps1
```

Ein End-to-End-Test benötigt einen Azure-Kontext mit Leserechten und vorhandenen Update-Manager-Bewertungsdaten.

## Key Decisions and Risks

- Rein lesender Reporting-Ansatz über Azure Resource Graph
- Pagination für mehr als 1.000 Ergebnisse
- Standardmäßig gelten Bewertungen nach sieben Tagen als veraltet
- Azure Update Manager hält Bewertungsdaten nur zeitlich begrenzt vor
- Ergebnisqualität hängt von erfolgreich ausgeführten Bewertungen und den Angaben des Betriebssystem-Paketdiensts ab
- `rebootSetting=Never` verhindert nur Azure-gesteuerte Neustarts; lokale Update-Richtlinien können davon unabhängig Neustarts auslösen
- Der initial freigegebene Pull des UCPI-Basis-Repositorys war mangels GitHub-Anmeldung nicht möglich

## Recent Changes

- Initiale Projektstruktur und separates Git-Repository angelegt
- Zentrale Update-Statusabfrage mit Authentifizierungs- und Exportoptionen implementiert
- Eigenständigen HTML-Bericht mit Zusammenfassung und farblichen Statusmarkierungen ergänzt
- Resource-Graph-Abfrage auf einen inline Join umgestellt, da Azure Resource Graph das zuvor verwendete Kusto-`let` nicht akzeptierte
- Separates, rein lesendes Skript für Defender-P2-, ESU-, Software-Assurance- und Windows-Server-Pay-as-you-go-Prüfungen ergänzt
- Separates Maintenance-Skript ergänzt: konkrete Updates, bestätigungspflichtige Installation mit `rebootSetting=Never` und separat bestätigter Azure-VM-Neustart
