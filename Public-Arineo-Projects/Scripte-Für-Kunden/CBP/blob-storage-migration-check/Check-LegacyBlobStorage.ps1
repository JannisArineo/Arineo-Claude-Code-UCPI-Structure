<#
.SYNOPSIS
    Zeigt alle Storage Accounts im Tenant oder einer Subscription inkl.
    Migrationsstatus (Legacy "BlobStorage"/"Storage" vs. bereits migriertes
    "StorageV2"). Legacy-Konten werden laut Azure Health Advisory VN1S-1V8
    am 13.10.2026 retired.

.DESCRIPTION
    Nutzt Azure Resource Graph (Search-AzGraph), um tenant-/subscription-
    uebergreifend, rein lesend ALLE Storage Accounts aufzulisten (auch schon
    migrierte), markiert dabei aber, welche noch Migrationsbedarf haben, und
    zaehlt diese am Ende. Aendert nichts an bestehenden Ressourcen.

.PARAMETER SubscriptionId
    Optional: nur diese Subscription pruefen statt aller zugaenglichen.

.PARAMETER OutputCsv
    Optional: Pfad fuer einen zusaetzlichen CSV-Export.

.EXAMPLE
    ./Check-LegacyBlobStorage.ps1

.EXAMPLE
    ./Check-LegacyBlobStorage.ps1 -SubscriptionId "10396-CBP-Azure-Hosting"

.EXAMPLE
    ./Check-LegacyBlobStorage.ps1 -OutputCsv .\legacy-blob-report.csv
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$SubscriptionId,

    [Parameter(Mandatory = $false)]
    [string]$OutputCsv
)

$ErrorActionPreference = "Stop"

if (-not (Get-Module -ListAvailable -Name Az.Accounts)) {
    Write-Error "Az PowerShell Module nicht installiert. Bitte zuerst 'Install-Module -Name Az -Scope CurrentUser' ausfuehren."
    exit 1
}

if (-not (Get-Module -ListAvailable -Name Az.ResourceGraph)) {
    Write-Host "Info: Modul 'Az.ResourceGraph' fehlt, wird installiert..."
    Install-Module -Name Az.ResourceGraph -Scope CurrentUser -Force -AllowClobber
}

$context = Get-AzContext
if (-not $context) {
    Write-Host "Info: Keine aktive Azure-Anmeldung gefunden, starte 'Connect-AzAccount'..."
    Connect-AzAccount | Out-Null

    $context = Get-AzContext
    if (-not $context) {
        Write-Error "Anmeldung fehlgeschlagen oder abgebrochen."
        exit 1
    }
}

$query = @"
resources
| where type == "microsoft.storage/storageaccounts"
| project name, resourceGroup, subscriptionId, kind, sku = sku.name, location, tags,
    MigrationNeeded = iff(kind in ("BlobStorage", "Storage"), "JA", "nein")
| order by MigrationNeeded desc, kind asc, name asc
"@

Write-Host "Liste alle Storage Accounts (inkl. Migrationsstatus)..."
Write-Host ""

$graphParams = @{ Query = $query }
if ($SubscriptionId) {
    $graphParams["Subscription"] = $SubscriptionId
}

$result = Search-AzGraph @graphParams

if (-not $result -or $result.Count -eq 0) {
    Write-Host "Keine Storage Accounts gefunden."
    exit 0
}

$result | Format-Table -Property name, resourceGroup, subscriptionId, kind, sku, location, MigrationNeeded -AutoSize

$needsMigration = @($result | Where-Object { $_.MigrationNeeded -eq "JA" })

Write-Host ""
Write-Host "Gesamt: $($result.Count) Storage Account(s) gefunden."
Write-Host "Davon muss migriert werden: $($needsMigration.Count) Storage Account(s)."

if ($OutputCsv) {
    $result | Select-Object name, resourceGroup, subscriptionId, kind, sku, location, MigrationNeeded |
        Export-Csv -Path $OutputCsv -NoTypeInformation -Encoding UTF8
    Write-Host "CSV-Export geschrieben nach: $OutputCsv"
}
