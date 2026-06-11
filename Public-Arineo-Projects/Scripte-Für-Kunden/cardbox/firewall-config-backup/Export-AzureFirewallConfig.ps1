#Requires -Version 5.1
<#
.SYNOPSIS
    Exportiert die komplette Azure Firewall Konfiguration als JSON (ARM-Template).
    Entspricht: Azure Portal -> Azure Firewall -> Export template -> Download

.DESCRIPTION
    - Meldet sich bei Azure an (falls noch nicht angemeldet)
    - Erkennt Firewalls und Subscriptions automatisch
    - Exportiert exakt dieselbe JSON wie der Portal-Export
    - Berechnet SHA-256 Hash zur Integritaetspruefung
    - Speichert lokal mit Zeitstempel und Metadaten-Datei
    - Optional: Upload in Azure Blob Storage
#>

Set-StrictMode -Off

# ======================================================================
# KONFIGURATION
# ======================================================================

# Lokaler Speicherpfad fuer Exporte (wird automatisch erstellt)
$ExportBasePath = "$env:USERPROFILE\Documents\FirewallBackups"

# ======================================================================
# HILFSFUNKTIONEN
# ======================================================================

function Write-Header([string]$Title) {
    Write-Host ""
    Write-Host ("=" * 70) -ForegroundColor Cyan
    Write-Host "  $Title" -ForegroundColor Cyan
    Write-Host ("=" * 70) -ForegroundColor Cyan
}

function Write-Section([string]$Title) {
    Write-Host ""
    Write-Host "[ $Title ]" -ForegroundColor Yellow
    Write-Host ("-" * 50) -ForegroundColor DarkGray
}

function Write-Ok([string]$Msg, [string]$Detail = "") {
    Write-Host "  [OK]   $Msg" -ForegroundColor Green
    if ($Detail -ne "") { Write-Host "         $Detail" -ForegroundColor DarkGray }
}

function Write-Info([string]$Msg) {
    Write-Host "  [INFO] $Msg" -ForegroundColor DarkCyan
}

function Write-Err([string]$Msg) {
    Write-Host "  [FEHLER] $Msg" -ForegroundColor Red
}

function Select-FromList {
    param([string]$Title, [array]$Items, [string]$DisplayProperty)
    if ($Items.Count -eq 0) { return $null }
    if ($Items.Count -eq 1) {
        Write-Info "$Title -> automatisch gewaehlt: $($Items[0].$DisplayProperty)"
        return $Items[0]
    }
    Write-Host ""
    Write-Host "  $Title" -ForegroundColor Yellow
    for ($i = 0; $i -lt $Items.Count; $i++) {
        Write-Host "  [$($i+1)] $($Items[$i].$DisplayProperty)" -ForegroundColor White
    }
    Write-Host ""
    do {
        $userInput = Read-Host "  Auswahl (1-$($Items.Count))"
        $num       = 0
        $valid     = [int]::TryParse($userInput, [ref]$num) -and $num -ge 1 -and $num -le $Items.Count
        if (-not $valid) { Write-Host "  Ungueltige Eingabe." -ForegroundColor Red }
    } while (-not $valid)
    return $Items[$num - 1]
}

function Get-SHA256([string]$FilePath) {
    $sha256    = [System.Security.Cryptography.SHA256]::Create()
    $stream    = [System.IO.File]::OpenRead($FilePath)
    $hashBytes = $sha256.ComputeHash($stream)
    $stream.Close()
    $sha256.Dispose()
    return -join ($hashBytes | ForEach-Object { $_.ToString("x2") })
}

# ======================================================================
# START
# ======================================================================

Clear-Host
Write-Header "AZURE FIREWALL - KONFIGURATIONSEXPORT"
Write-Host "  Datum: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Host "  Speicherort: $ExportBasePath"

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# Az-Module laden
foreach ($mod in @("Az.Accounts","Az.Network","Az.Storage","Az.Resources")) {
    try { Import-Module $mod -ErrorAction Stop }
    catch {
        Write-Err "Modul '$mod' fehlt. Bitte zuerst Test-AzureFirewallBackupPaths.ps1 ausfuehren."
        exit 1
    }
}

# ======================================================================
# 1. AZURE-ANMELDUNG
# ======================================================================

Write-Section "1. AZURE-ANMELDUNG"

try {
    $context = Get-AzContext -ErrorAction Stop
    if ($null -eq $context) { throw "Nicht angemeldet" }
    Write-Ok "Bereits angemeldet" "Account: $($context.Account.Id)"
} catch {
    Write-Host "  Azure-Anmeldung wird gestartet..." -ForegroundColor Yellow
    try {
        Connect-AzAccount -ErrorAction Stop | Out-Null
        Write-Ok "Anmeldung erfolgreich"
    } catch {
        Write-Err "Anmeldung fehlgeschlagen: $($_.Exception.Message)"
        exit 1
    }
}

# ======================================================================
# 2. SUBSCRIPTION
# ======================================================================

Write-Section "2. SUBSCRIPTION"

$subscriptions = Get-AzSubscription -ErrorAction Stop | Where-Object { $_.State -eq "Enabled" }
$selectedSub   = Select-FromList -Title "Subscription auswaehlen:" -Items @($subscriptions) -DisplayProperty "Name"
Set-AzContext -SubscriptionId $selectedSub.Id -ErrorAction Stop | Out-Null
Write-Ok "Subscription gewaehlt" "$($selectedSub.Name) | $($selectedSub.Id)"

# ======================================================================
# 3. FIREWALL AUSWAEHLEN
# ======================================================================

Write-Section "3. AZURE FIREWALL"

Write-Host "  Suche Firewalls..." -ForegroundColor DarkCyan
$firewalls = Get-AzFirewall -ErrorAction Stop
if (-not $firewalls -or $firewalls.Count -eq 0) {
    Write-Err "Keine Azure Firewalls in dieser Subscription gefunden."
    exit 1
}

$firewall = Select-FromList -Title "Firewall auswaehlen:" -Items @($firewalls) -DisplayProperty "Name"
Write-Ok "Firewall gewaehlt" "Name: $($firewall.Name) | RG: $($firewall.ResourceGroupName)"

# Firewall Resource ID
$firewallId = "/subscriptions/$($selectedSub.Id)/resourceGroups/$($firewall.ResourceGroupName)/providers/Microsoft.Network/azureFirewalls/$($firewall.Name)"

# ======================================================================
# 4. EXPORT: ARM-TEMPLATE (identisch mit Portal-Export)
# ======================================================================

Write-Section "4. EXPORT (ARM-TEMPLATE)"

# Zeitstempel und Dateinamen
$timestamp  = Get-Date -Format "yyyyMMdd-HHmmss"
$safeSubName = $selectedSub.Name -replace "[^a-zA-Z0-9-]", ""
$safeFwName  = $firewall.Name   -replace "[^a-zA-Z0-9-]", ""
$exportDir   = Join-Path $ExportBasePath "$safeSubName\$safeFwName"
$jsonFile    = Join-Path $exportDir "$($safeFwName)_$timestamp.json"
$metaFile    = Join-Path $exportDir "$($safeFwName)_$timestamp.meta.json"

# Verzeichnis erstellen
if (-not (Test-Path $exportDir)) {
    New-Item -ItemType Directory -Path $exportDir -Force | Out-Null
}

Write-Host "  Exportiere ARM-Template..." -ForegroundColor DarkCyan

try {
    # Exakt der gleiche Export wie Portal -> "Export template"
    $exportParams = @{
        ResourceGroupName            = $firewall.ResourceGroupName
        Resource                     = @($firewallId)
        IncludeParameterDefaultValue = $true
        Force                        = $true
        Path                         = $jsonFile
        ErrorAction                  = "Stop"
    }
    Export-AzResourceGroup @exportParams | Out-Null

    if (-not (Test-Path $jsonFile)) {
        throw "Exportdatei wurde nicht erstellt."
    }

    $fileSizeKB = [math]::Round((Get-Item $jsonFile).Length / 1KB, 1)
    Write-Ok "ARM-Template exportiert" "Groesse: $fileSizeKB KB"
    Write-Info "  Datei: $jsonFile"

} catch {
    Write-Err "Export fehlgeschlagen: $($_.Exception.Message)"
    exit 1
}

# ======================================================================
# 5. SHA-256 HASH
# ======================================================================

Write-Section "5. INTEGRITAET"

$hash = Get-SHA256 -FilePath $jsonFile
Write-Ok "SHA-256 Hash berechnet" $hash

# ======================================================================
# 6. METADATEN-DATEI ERSTELLEN
# ======================================================================

$meta = [ordered]@{
    ExportTimestamp    = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    ExportTimestampUTC = (Get-Date).ToUniversalTime().ToString("yyyy-MM-dd HH:mm:ss")
    Subscription       = $selectedSub.Name
    SubscriptionId     = $selectedSub.Id
    FirewallName       = $firewall.Name
    FirewallRG         = $firewall.ResourceGroupName
    FirewallLocation   = $firewall.Location
    FirewallId         = $firewallId
    ExportFile         = Split-Path $jsonFile -Leaf
    FileSizeBytes      = (Get-Item $jsonFile).Length
    SHA256             = $hash
    ExportedBy         = (Get-AzContext).Account.Id
    ExportType         = "ARM-Template (Portal-aequivalent)"
}

$meta | ConvertTo-Json | Out-File -FilePath $metaFile -Encoding UTF8
Write-Ok "Metadaten gespeichert" $metaFile

# ======================================================================
# ZUSAMMENFASSUNG
# ======================================================================

Write-Header "EXPORT ABGESCHLOSSEN"
Write-Host ""
Write-Host "  Firewall:    $($firewall.Name)"
Write-Host "  Zeitstempel: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Host "  JSON-Datei:  $jsonFile"
Write-Host "  Meta-Datei:  $metaFile"
Write-Host "  SHA-256:     $hash"
Write-Host ""
Write-Host ("=" * 70) -ForegroundColor Cyan
Write-Host ""

# Explorer direkt oeffnen
Start-Process explorer.exe $exportDir
