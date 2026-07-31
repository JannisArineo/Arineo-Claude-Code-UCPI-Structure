# Azure Update Status Report

Dieses PowerShell-Skript liest den zentralen Update-Status von Azure-VMs und Azure-Arc-fähigen Servern aus Azure Update Manager. Es verwendet ausschließlich lesende Azure-Resource-Graph-Abfragen und verändert keine Maschinen, Updates oder Wartungskonfigurationen.

## Voraussetzungen

- Windows PowerShell 5.1 oder PowerShell 7
- PowerShell-Module `Az.Accounts` und `Az.ResourceGraph`
- mindestens Leserechte auf den auszuwertenden Azure-Abonnements und Ressourcen
- vorhandene Update-Manager-Bewertungsdaten für aussagekräftige Ergebnisse

```powershell
Install-Module Az.Accounts -Scope CurrentUser
Install-Module Az.ResourceGraph -Scope CurrentUser
```

Azure Update Manager hält die jüngste Bewertungshistorie im Azure Resource Graph nur für einen begrenzten Zeitraum vor. Maschinen ohne aktuelle Bewertung erscheinen deshalb als `NoAssessment` oder `Stale`, nicht automatisch als fehlerhaft.

## Verwendung

Mit einem bereits angemeldeten Azure-Kontext:

```powershell
Connect-AzAccount
./Get-AzureUpdateStatus.ps1
```

Bestimmte Abonnements abfragen und als CSV exportieren:

```powershell
./Get-AzureUpdateStatus.ps1 `
    -SubscriptionId '00000000-0000-0000-0000-000000000000' `
    -OutputFormat Csv `
    -OutputPath './reports/update-status.csv'
```

Als eigenständigen HTML-Bericht mit Zusammenfassung und farblichen Statusmarkierungen ausgeben:

```powershell
./Get-AzureUpdateStatus.ps1 `
    -OutputFormat Html `
    -OutputPath './reports/update-status.html'
```

Interaktive Anmeldung und Filter:

```powershell
./Get-AzureUpdateStatus.ps1 `
    -Authentication Interactive `
    -TenantId '00000000-0000-0000-0000-000000000000' `
    -ResourceGroupName 'rg-production' `
    -MachineName 'server-01', 'server-02' `
    -OutputFormat Object
```

Aus einer Azure Automation Account Managed Identity:

```powershell
./Get-AzureUpdateStatus.ps1 `
    -Authentication ManagedIdentity `
    -OutputFormat Json `
    -OutputPath './update-status.json'
```

Bei einer benutzerzugewiesenen Managed Identity zusätzlich `-ManagedIdentityAccountId '<Client-ID>'` angeben.

## Statuswerte

| Wert | Bedeutung |
|---|---|
| `UpToDate` | Aktuelle Bewertung vorhanden, keine verfügbaren Updates gemeldet |
| `UpdatesAvailable` | Aktuelle Bewertung mit mindestens einem verfügbaren Update |
| `Stale` | Bewertung ist älter als `AssessmentMaxAgeDays`, standardmäßig sieben Tage |
| `NoAssessment` | Für die Maschine wurde keine Bewertung gefunden |

Die Update-Klassifikation hängt vom Betriebssystem und dessen Paketdienst ab. Linux-Paketmanager melden Updates häufig unter `other`; Windows-Systeme typischerweise unter `critical`, `security` oder `updates`.

## Ausgabe und Automatisierung

- `Table`: kompakte Konsolenausgabe (Standard)
- `Object`: PowerShell-Objekte zur Weiterverarbeitung in Pipelines
- `Csv`: CSV-Datei; ohne `OutputPath` wird ein Zeitstempel-Dateiname erzeugt
- `Json`: JSON-Datei; ohne `OutputPath` wird ein Zeitstempel-Dateiname erzeugt
- `Html`: eigenständiger HTML-Bericht; ohne `OutputPath` wird ein Zeitstempel-Dateiname erzeugt

Für Azure Automation müssen die Module `Az.Accounts` und `Az.ResourceGraph` im Automation Account verfügbar sein. Der Managed Identity wird mindestens die Rolle `Reader` im gewünschten Abfragebereich benötigt.

## Lokale Prüfung

Die Prüfung benötigt keine Azure-Anmeldung und validiert Syntax sowie die wesentlichen Resource-Graph-Bestandteile:

```powershell
./Test-Project.ps1
```

## Separate Prüfung der Update-Manager-Kostenabdeckung

`Get-AzureUpdateManagerCostCoverage.ps1` bewertet die technisch sichtbare Kostenabdeckung für Azure-VMs und Arc-Server. Geprüft werden Defender for Servers P2, aktive Arc-ESU-Zuweisungen, Software Assurance und Windows Server Pay-as-you-go. Das Ergebnis ist eine Schätzung und keine verbindliche Lizenz- oder Rechnungsprüfung.

```powershell
./Get-AzureUpdateManagerCostCoverage.ps1 `
    -OutputFormat Html `
    -OutputPath './reports/update-manager-cost-coverage.html'
```

Mögliche Ergebnisse:

| Wert | Bedeutung |
|---|---|
| `Covered` | Technisch eindeutige Abdeckung oder Azure-VM erkannt |
| `LikelyCovered` | Lizenzmerkmal erkannt, Sonderfälle müssen geprüft werden |
| `PotentiallyChargeable` | Keine sichtbare Abdeckung; Listenpreis wird als Maximalschätzung angesetzt |
| `Unknown` | Prüfung war aufgrund fehlender Daten, Provider oder Berechtigungen nicht vollständig |

Standardmäßig rechnet das Skript für potenziell kostenpflichtige Arc-Server mit 5 USD pro Monat. Der Wert kann über `-ArcMonthlyListPriceUsd` angepasst werden. Individuelle Verträge, Rabatte und tatsächlich fakturierte Kosten werden nicht ermittelt.

Technische Quellen:

- [Defender-for-Cloud-Pricing-API](https://learn.microsoft.com/rest/api/defenderforcloud/pricings/get)
- [Azure-Arc-Lizenzprofil abrufen](https://learn.microsoft.com/rest/api/hybridcompute/license-profiles/get)
- [Azure Update Manager – Preis-FAQ](https://learn.microsoft.com/azure/update-manager/update-manager-faq)

## Konkrete Updates und kontrollierte Installation

`Invoke-AzureUpdateMaintenance.ps1` zeigt konkrete ausstehende Updates an und kann Updates kontrolliert installieren. Patchinstallationen setzen immer `rebootSetting = Never`; ein Neustart wird dadurch nicht automatisch ausgeführt.

```powershell
# Konkrete ausstehende Updates anzeigen
./Invoke-AzureUpdateMaintenance.ps1 -Mode Report

# Installation zunächst simulieren
./Invoke-AzureUpdateMaintenance.ps1 `
    -Mode Install `
    -SubscriptionId '<Subscription-ID>' `
    -ResourceGroupName '<Resource-Group>' `
    -MachineName 'SERVER-01' `
    -WhatIf

# Critical- und Security-Updates nach interaktiver Bestätigung installieren
./Invoke-AzureUpdateMaintenance.ps1 `
    -Mode Install `
    -SubscriptionId '<Subscription-ID>' `
    -ResourceGroupName '<Resource-Group>' `
    -MachineName 'SERVER-01'
```

Ein Neustart ist eine separate Aktion und erfordert für jede Zielmaschine eine ausdrückliche interaktive Bestätigung:

```powershell
./Invoke-AzureUpdateMaintenance.ps1 `
    -Mode Restart `
    -SubscriptionId '<Subscription-ID>' `
    -ResourceGroupName '<Resource-Group>' `
    -MachineName 'AZURE-VM-01'
```

Direkter Neustart wird nur für Azure-VMs unterstützt. Klassische Arc-enabled Server werden als `ManualRequired` gemeldet, da die stabile Hybrid-Compute-API keine direkte Restart-Aktion anbietet. Ein Arc-Neustart über Run Command wurde bewusst nicht automatisiert, weil diese Funktion derzeit Preview ist.

Optional schließt `-ExcludeWindowsUpdatesRequiringReboot` Windows-Updates aus, die laut Update-Metadaten einen Neustart benötigen. Ohne diesen Schalter werden die Updates installiert, der erforderliche Neustart bleibt jedoch ausstehend.

`rebootSetting=Never` verhindert den durch Azure Update Manager ausgelösten Neustart. Davon unabhängige lokale Gruppenrichtlinien oder Windows-Update-Registry-Einstellungen können weiterhin einen Neustart veranlassen. Vor dem produktiven Einsatz müssen insbesondere die Richtlinien für automatische Neustarts geprüft und mit dem gewünschten Wartungsablauf abgestimmt werden.

## Technische Grundlage

- [Azure Update Manager-Daten über Azure Resource Graph abfragen](https://learn.microsoft.com/azure/update-manager/query-logs)
- [Beispielabfragen für Azure Update Manager](https://learn.microsoft.com/azure/update-manager/sample-query-logs)
- [Resource-Graph-Ergebnisse mit PowerShell paginieren](https://learn.microsoft.com/azure/governance/resource-graph/paginate-powershell)
