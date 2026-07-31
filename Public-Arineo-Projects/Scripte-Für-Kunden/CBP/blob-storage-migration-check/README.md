# Blob Storage Migration Check (CBP)

Hintergrund: Azure Health Advisory (Tracking-ID `VN1S-1V8`) für Subscription
`10396-CBP-Azure-Hosting`. Legacy "Blob Storage"-Konten werden am
13. Oktober 2026 retired und müssen vorher zu General Purpose v2 (GPv2)
migriert werden. Ab dem 1. September 2026 können keine neuen Legacy-Konten
mehr angelegt werden.

> Hinweis zur Ablage: Die `ArchitekturRegel.MD` schreibt für neue Skripte
> grundsätzlich Bash vor. Diese PowerShell-Variante ist eine explizite
> Ausnahme auf Wunsch des Nutzers.

## Was das Skript macht

`Check-LegacyBlobStorage.ps1` listet per Azure Resource Graph
(tenant-/subscription-übergreifend, rein lesend) **alle** Storage Accounts
auf – auch die, die bereits auf `StorageV2` migriert sind – und markiert pro
Zeile in der Spalte `MigrationNeeded`, ob noch Handlungsbedarf besteht:

- `MigrationNeeded = JA` – `Kind: BlobStorage` (Legacy Blob-only, das
  eigentliche Advisory-Ziel) oder `Kind: Storage` (Legacy V1, gleiche
  Migrationsrichtung, nicht Teil des Advisories, aber ebenfalls veraltet)
- `MigrationNeeded = nein` – bereits `Kind: StorageV2`

Ausgabe: Name, Resource Group, Subscription-ID, Kind, SKU, Region und
Migrationsstatus als Tabelle in der Konsole, optional zusätzlich als
CSV-Export. Am Ende zeigt das Skript die Gesamtzahl aller gefundenen
Accounts sowie separat die Anzahl, die noch migriert werden muss.

Das Skript ändert nichts an bestehenden Ressourcen – reine Bestandsaufnahme.

## Voraussetzungen

- PowerShell 7+ empfohlen
- Az PowerShell-Modul (`Install-Module -Name Az -Scope CurrentUser`)
- Az.ResourceGraph-Modul (wird automatisch nachinstalliert, falls nicht vorhanden)
- Reader-Rechte auf die zu prüfenden Subscriptions

Eine Anmeldung ist keine harte Voraussetzung: Ist noch keine aktive
Azure-Session vorhanden, startet das Skript automatisch den interaktiven
Login (`Connect-AzAccount`) und fährt danach fort.

## Nutzung

```powershell
# Alle Subscriptions, auf die der angemeldete Account Zugriff hat
./Check-LegacyBlobStorage.ps1

# Nur eine bestimmte Subscription
./Check-LegacyBlobStorage.ps1 -SubscriptionId 10396-CBP-Azure-Hosting

# Ergebnis zusätzlich als CSV exportieren
./Check-LegacyBlobStorage.ps1 -OutputCsv .\legacy-blob-report.csv
```

Skript als Datei ausführen (nicht Inhalt in die Konsole pasten – ein
mehrzeiliger `param()`-Block wird beim Copy-Paste in eine interaktive
Session vom Parser zerlegt):

```powershell
cd "Pfad\zu\blob-storage-migration-check"
.\Check-LegacyBlobStorage.ps1
```

## Nächste Schritte nach dem Check

Für jeden Account mit `MigrationNeeded = JA`:

1. Migration zu GPv2 über Azure Portal (Storage Account → Configuration →
   "Upgrade to GPv2") oder Az CLI/PowerShell (`az storage account update --kind StorageV2`
   bzw. `Set-AzStorageAccount -Kind StorageV2`).
2. Bei Azure-Databricks-verwalteten Storage Accounts: keine manuelle Aktion
   nötig, Microsoft führt die Migration automatisch durch.
3. Nach der Migration erneut mit diesem Skript prüfen, ob der Account nur
   noch mit `MigrationNeeded = nein` auftaucht.

Ohne Migration bis 13.10.2026 migriert Microsoft die Konten automatisch,
was zu höheren Kosten führen kann.
