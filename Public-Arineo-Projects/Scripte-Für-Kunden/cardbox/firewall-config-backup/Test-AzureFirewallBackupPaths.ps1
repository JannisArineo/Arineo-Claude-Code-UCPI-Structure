#Requires -Version 5.1
<#
.SYNOPSIS
    Testet alle Voraussetzungen fuer das Azure Firewall Konfigurations-Backup.
    READ-ONLY - keine Ressourcen werden veraendert oder erstellt.

.DESCRIPTION
    Das Skript meldet sich bei Azure an und erkennt alle relevanten Ressourcen
    automatisch. Der Benutzer waehlt nur aus, was gefunden wurde.
    Keine manuellen Parameter noetig.
#>

Set-StrictMode -Off

# ======================================================================
# HILFSFUNKTIONEN
# ======================================================================

$script:PassCount = 0
$script:WarnCount = 0
$script:FailCount = 0
$script:Results   = @()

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

function Write-Pass([string]$Msg, [string]$Detail = "") {
    Write-Host "  [PASS] $Msg" -ForegroundColor Green
    if ($Detail -ne "") { Write-Host "         $Detail" -ForegroundColor DarkGray }
    $script:PassCount++
    $script:Results += New-Object PSObject -Property @{Status="PASS";Test=$Msg;Detail=$Detail}
}

function Write-Warn([string]$Msg, [string]$Detail = "") {
    Write-Host "  [WARN] $Msg" -ForegroundColor Yellow
    if ($Detail -ne "") { Write-Host "         $Detail" -ForegroundColor DarkGray }
    $script:WarnCount++
    $script:Results += New-Object PSObject -Property @{Status="WARN";Test=$Msg;Detail=$Detail}
}

function Write-Fail([string]$Msg, [string]$Detail = "") {
    Write-Host "  [FAIL] $Msg" -ForegroundColor Red
    if ($Detail -ne "") { Write-Host "         $Detail" -ForegroundColor DarkGray }
    $script:FailCount++
    $script:Results += New-Object PSObject -Property @{Status="FAIL";Test=$Msg;Detail=$Detail}
}

function Write-Info([string]$Msg) {
    Write-Host "  [INFO] $Msg" -ForegroundColor DarkCyan
}

function Select-FromList {
    param(
        [string]$Title,
        [array]$Items,
        [string]$DisplayProperty
    )
    if ($Items.Count -eq 0) { return $null }
    if ($Items.Count -eq 1) { return $Items[0] }

    Write-Host ""
    Write-Host "  $Title" -ForegroundColor Yellow
    for ($i = 0; $i -lt $Items.Count; $i++) {
        $display = if ($DisplayProperty -ne "") { $Items[$i].$DisplayProperty } else { $Items[$i] }
        Write-Host "  [$($i+1)] $display" -ForegroundColor White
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

# ======================================================================
# START
# ======================================================================

Clear-Host
Write-Header "AZURE FIREWALL BACKUP - PFADTEST (READ-ONLY)"
Write-Host "  Datum: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

# ======================================================================
# 0. SYSTEMVORAUSSETZUNGEN
# ======================================================================

Write-Section "0. SYSTEMVORAUSSETZUNGEN"

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if ($isAdmin) { Write-Pass "Laeuft als Administrator" }
else          { Write-Warn "Kein Administrator" "Az-Module koennen nicht automatisch installiert werden" }

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Write-Pass "TLS 1.2 aktiviert"

# Az-Module pruefen und installieren
$requiredModules = @("Az.Accounts","Az.Network","Az.Storage","Az.Monitor")
foreach ($modName in $requiredModules) {
    $mod = Get-Module -ListAvailable -Name $modName | Sort-Object Version -Descending | Select-Object -First 1
    if ($mod) {
        Write-Pass "Modul vorhanden: $modName" "v$($mod.Version)"
    } elseif ($isAdmin) {
        Write-Host "  [    ] Installiere $modName ..." -ForegroundColor DarkCyan -NoNewline
        try {
            if (-not (Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue)) {
                Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope AllUsers | Out-Null
            }
            Install-Module -Name $modName -Force -AllowClobber -Scope AllUsers -ErrorAction Stop
            Write-Host "`r  [PASS] Modul installiert: $modName              " -ForegroundColor Green
            $script:PassCount++
        } catch {
            Write-Host ""
            Write-Fail "Modul konnte nicht installiert werden: $modName" $_.Exception.Message
        }
    } else {
        Write-Fail "Modul fehlt: $modName" "Als Administrator ausfuehren fuer automatische Installation"
    }
}

foreach ($modName in $requiredModules) {
    try { Import-Module $modName -ErrorAction Stop } catch { }
}

# ======================================================================
# 1. AZURE-ANMELDUNG
# ======================================================================

Write-Section "1. AZURE-ANMELDUNG"

try {
    $context = Get-AzContext -ErrorAction Stop
    if ($null -eq $context) { throw "Nicht angemeldet" }
    Write-Pass "Bereits angemeldet" "Account: $($context.Account.Id)"
} catch {
    Write-Host "  Azure-Anmeldung wird gestartet..." -ForegroundColor Yellow
    try {
        Connect-AzAccount -ErrorAction Stop | Out-Null
        $context = Get-AzContext -ErrorAction Stop
        Write-Pass "Anmeldung erfolgreich" "Account: $($context.Account.Id)"
    } catch {
        Write-Fail "Anmeldung fehlgeschlagen" $_.Exception.Message
        exit 1
    }
}

# ======================================================================
# 2. SUBSCRIPTION AUSWAEHLEN
# ======================================================================

Write-Section "2. SUBSCRIPTION"

try {
    $subscriptions = Get-AzSubscription -ErrorAction Stop | Where-Object { $_.State -eq "Enabled" }
    if ($subscriptions.Count -eq 0) {
        Write-Fail "Keine aktiven Subscriptions gefunden"
        exit 1
    }

    $selectedSub = Select-FromList -Title "Subscription auswaehlen:" `
        -Items $subscriptions -DisplayProperty "Name"

    Set-AzContext -SubscriptionId $selectedSub.Id -ErrorAction Stop | Out-Null
    Write-Pass "Subscription gewaehlt" "Name: $($selectedSub.Name) | ID: $($selectedSub.Id)"
} catch {
    Write-Fail "Subscription-Auswahl fehlgeschlagen" $_.Exception.Message
    exit 1
}

$currentAccount = (Get-AzContext).Account

# ======================================================================
# 3. AZURE FIREWALL ERKENNEN
# ======================================================================

Write-Section "3. AZURE FIREWALL"

$firewall = $null
try {
    Write-Host "  Suche Azure Firewalls in der Subscription..." -ForegroundColor DarkCyan
    $firewalls = Get-AzFirewall -ErrorAction Stop

    if ($null -eq $firewalls -or $firewalls.Count -eq 0) {
        Write-Fail "Keine Azure Firewalls in dieser Subscription gefunden"
    } else {
        $firewall = Select-FromList -Title "Azure Firewall auswaehlen:" `
            -Items @($firewalls) -DisplayProperty "Name"

        Write-Pass "Firewall gewaehlt" "Name: $($firewall.Name) | RG: $($firewall.ResourceGroupName) | Status: $($firewall.ProvisioningState)"
        Write-Info "  Standort: $($firewall.Location)"
        if ($firewall.Sku) { Write-Info "  SKU: $($firewall.Sku.Name) | Tier: $($firewall.Sku.Tier)" }

        if ($firewall.FirewallPolicy) {
            Write-Pass "Firewall hat Policy verknuepft"
        } else {
            Write-Warn "Keine Firewall Policy verknuepft" "Classic Rules - kein Policy-Export moeglich"
        }
    }
} catch {
    Write-Fail "Firewall konnte nicht abgefragt werden" $_.Exception.Message
    Write-Info "  Pruefen: Reader-Berechtigung in der Subscription"
}

# ======================================================================
# 4. FIREWALL POLICY ERKENNEN
# ======================================================================

Write-Section "4. FIREWALL POLICY & RULE COLLECTIONS"

$policy          = $null
$policyRG        = ""
$policyName      = ""

try {
    Write-Host "  Suche Firewall Policies..." -ForegroundColor DarkCyan

    # Wenn Firewall eine Policy hat, direkt daraus lesen
    if ($null -ne $firewall -and $firewall.FirewallPolicy) {
        $policyId   = $firewall.FirewallPolicy.Id
        $policyRG   = ($policyId -split "/")[4]
        $policyName = ($policyId -split "/")[-1]
        $policy     = Get-AzFirewallPolicy -ResourceGroupName $policyRG -Name $policyName -ErrorAction Stop
        Write-Pass "Firewall Policy erkannt (aus Firewall-Verknuepfung)" "Name: $($policy.Name) | RG: $policyRG"
    } else {
        # Alle Policies in Subscription suchen
        $allPolicies = Get-AzFirewallPolicy -ErrorAction Stop
        if ($null -eq $allPolicies -or $allPolicies.Count -eq 0) {
            Write-Warn "Keine Firewall Policies gefunden"
        } else {
            $policy = Select-FromList -Title "Firewall Policy auswaehlen:" `
                -Items @($allPolicies) -DisplayProperty "Name"
            $policyRG   = $policy.ResourceGroupName
            $policyName = $policy.Name
            Write-Pass "Firewall Policy gewaehlt" "Name: $($policy.Name) | RG: $policyRG"
        }
    }

    if ($null -ne $policy) {
        if ($policy.Sku) { Write-Info "  Tier: $($policy.Sku.Tier)" }

        # Rule Collection Groups
        try {
            $rcGroups = Get-AzFirewallPolicyRuleCollectionGroup `
                -FirewallPolicyName $policyName `
                -ResourceGroupName $policyRG -ErrorAction Stop

            if ($rcGroups -and $rcGroups.Count -gt 0) {
                Write-Pass "Rule Collection Groups lesbar" "Anzahl: $($rcGroups.Count)"
                foreach ($rcg in $rcGroups) {
                    $rcCount = 0
                    if ($rcg.Properties -and $rcg.Properties.RuleCollection) {
                        $rcCount = $rcg.Properties.RuleCollection.Count
                    }
                    Write-Info "  Gruppe: $($rcg.Name) | Collections: $rcCount | Prioritaet: $($rcg.Properties.Priority)"
                }
            } else {
                Write-Warn "Keine Rule Collection Groups gefunden" "Policy ist leer"
            }
        } catch {
            Write-Fail "Rule Collection Groups nicht lesbar" $_.Exception.Message
        }
    }
} catch {
    Write-Fail "Firewall Policy konnte nicht abgefragt werden" $_.Exception.Message
}

# ======================================================================
# 5. JSON-EXPORT SIMULATION
# ======================================================================

Write-Section "5. JSON-EXPORT & SHA-256 HASH (SIMULATION)"

if ($null -ne $firewall) {
    try {
        $testJson   = $firewall | ConvertTo-Json -Depth 15 -ErrorAction Stop
        $jsonBytes  = [System.Text.Encoding]::UTF8.GetBytes($testJson)
        $sha256     = [System.Security.Cryptography.SHA256]::Create()
        $hashStr    = -join ($sha256.ComputeHash($jsonBytes) | ForEach-Object { $_.ToString("x2") })
        $sha256.Dispose()
        Write-Pass "JSON-Serialisierung Firewall erfolgreich" "Groesse: $([math]::Round($jsonBytes.Length/1KB,1)) KB"
        Write-Pass "SHA-256 Hash berechnet" $hashStr
    } catch {
        Write-Fail "JSON-Serialisierung fehlgeschlagen" $_.Exception.Message
    }
}

if ($null -ne $policy) {
    try {
        $policyBytes = [System.Text.Encoding]::UTF8.GetBytes(($policy | ConvertTo-Json -Depth 15))
        Write-Pass "JSON-Serialisierung Policy erfolgreich" "Groesse: $([math]::Round($policyBytes.Length/1KB,1)) KB"
    } catch {
        Write-Fail "Policy JSON-Serialisierung fehlgeschlagen" $_.Exception.Message
    }
}

# ======================================================================
# 6. STORAGE ACCOUNT & CONTAINER ERKENNEN
# ======================================================================

Write-Section "6. STORAGE ACCOUNT & CONTAINER"

$storageAccount  = $null
$ContainerName   = ""

try {
    Write-Host "  Suche Storage Accounts..." -ForegroundColor DarkCyan
    $allStorage = Get-AzStorageAccount -ErrorAction Stop

    if ($null -eq $allStorage -or $allStorage.Count -eq 0) {
        Write-Fail "Keine Storage Accounts in dieser Subscription gefunden"
    } else {
        $storageAccount = Select-FromList -Title "Storage Account fuer Backup auswaehlen:" `
            -Items @($allStorage) -DisplayProperty "StorageAccountName"

        Write-Pass "Storage Account gewaehlt" "Name: $($storageAccount.StorageAccountName) | RG: $($storageAccount.ResourceGroupName)"
        Write-Info "  SKU: $($storageAccount.Sku.Name) | Standort: $($storageAccount.Location)"

        if ($storageAccount.EnableHttpsTrafficOnly -eq $true) {
            Write-Pass "HTTPS-Only aktiviert"
        } else {
            Write-Warn "HTTPS-Only NICHT aktiviert"
        }

        $encSource = $storageAccount.Encryption.KeySource
        if ($encSource -eq "Microsoft.Keyvault") {
            Write-Pass "Verschluesselung: Customer Managed Keys (CMK)"
        } elseif ($encSource -eq "Microsoft.Storage") {
            Write-Pass "Verschluesselung: Microsoft Managed Keys"
        } else {
            Write-Warn "Verschluesselungsstatus unklar" "KeySource: $encSource"
        }

        # Container suchen
        try {
            $ctx        = $storageAccount.Context
            $containers = Get-AzStorageContainer -Context $ctx -ErrorAction Stop

            if ($null -eq $containers -or $containers.Count -eq 0) {
                Write-Warn "Keine Container im Storage Account gefunden"
            } else {
                $selectedContainer = Select-FromList -Title "Backup-Container auswaehlen:" `
                    -Items @($containers) -DisplayProperty "Name"
                $ContainerName = $selectedContainer.Name
                Write-Pass "Container gewaehlt: $ContainerName"

                $pub = $selectedContainer.PublicAccess
                if ($null -eq $pub -or $pub.ToString() -eq "Off") {
                    Write-Pass "Container Public Access deaktiviert (korrekt)"
                } else {
                    Write-Fail "Container Public Access aktiviert!" "PublicAccess: $pub"
                }

                try {
                    $blobs = Get-AzStorageBlob -Container $ContainerName -Context $ctx -MaxCount 1 -ErrorAction Stop
                    Write-Pass "Blob-Lesezugriff funktioniert"
                    if ($blobs -and $blobs.Count -gt 0) { Write-Info "  Vorhandene Blobs gefunden" }
                    else                                 { Write-Info "  Container ist leer" }
                } catch {
                    Write-Warn "Blob-Lesezugriff eingeschraenkt" $_.Exception.Message
                }
            }
        } catch {
            Write-Fail "Container konnten nicht abgefragt werden" $_.Exception.Message
        }

        # Soft Delete & Versionierung
        try {
            $blobProps = Get-AzStorageBlobServiceProperty `
                -StorageAccountName $storageAccount.StorageAccountName `
                -ResourceGroupName  $storageAccount.ResourceGroupName -ErrorAction Stop

            if ($blobProps.DeleteRetentionPolicy -and $blobProps.DeleteRetentionPolicy.Enabled) {
                Write-Pass "Soft Delete aktiviert" "Aufbewahrung: $($blobProps.DeleteRetentionPolicy.Days) Tage"
            } else {
                Write-Warn "Soft Delete NICHT aktiviert" "Empfehlung: mind. 30 Tage"
            }

            if ($blobProps.IsVersioningEnabled -eq $true) {
                Write-Pass "Blob-Versionierung aktiviert"
            } else {
                Write-Warn "Blob-Versionierung NICHT aktiviert"
            }
        } catch {
            Write-Warn "Blob-Service-Eigenschaften nicht auslesbar" $_.Exception.Message
        }
    }
} catch {
    Write-Fail "Storage Accounts konnten nicht abgefragt werden" $_.Exception.Message
}

# ======================================================================
# 7. LOG ANALYTICS (optional)
# ======================================================================

Write-Section "7. LOG ANALYTICS WORKSPACE (optional)"

try {
    $workspaces = Get-AzOperationalInsightsWorkspace -ErrorAction Stop
    if ($workspaces -and $workspaces.Count -gt 0) {
        $answer = Read-Host "  $($workspaces.Count) Workspace(s) gefunden. Pruefen? (j/n)"
        if ($answer -eq "j") {
            $ws = Select-FromList -Title "Log Analytics Workspace auswaehlen:" `
                -Items @($workspaces) -DisplayProperty "Name"
            Write-Pass "Log Analytics Workspace gefunden" "Name: $($ws.Name) | Retention: $($ws.RetentionInDays) Tage"
            Write-Info "  SKU: $($ws.Sku)"
        } else {
            Write-Warn "Log Analytics uebersprungen"
        }
    } else {
        Write-Warn "Kein Log Analytics Workspace in dieser Subscription gefunden"
    }
} catch {
    Write-Warn "Log Analytics konnten nicht abgefragt werden" $_.Exception.Message
}

# ======================================================================
# 8. ROLLENZUWEISUNGEN
# ======================================================================

Write-Section "8. ROLLENZUWEISUNGEN (aktueller Account)"

try {
    $roles = Get-AzRoleAssignment -ErrorAction Stop | Where-Object {
        $_.SignInName -eq $currentAccount.Id -or $_.ObjectId -eq $currentAccount.Id
    }
    if ($roles -and $roles.Count -gt 0) {
        Write-Pass "Rollenzuweisungen auslesbar: $($roles.Count)"
        foreach ($r in $roles) {
            Write-Info "  $($r.RoleDefinitionName) | Scope: $($r.Scope)"
        }
    } else {
        Write-Warn "Keine direkten Rollenzuweisungen lesbar" "Ggf. Gruppenrechte oder Managed Identity"
    }
} catch {
    Write-Warn "Rollenzuweisungen konnten nicht gelesen werden" $_.Exception.Message
}

Write-Host ""
Write-Info "Erwartete Mindest-Berechtigungen fuer das Backup-Runbook:"
if ($null -ne $firewall)       { Write-Info "  Reader -> RG: $($firewall.ResourceGroupName)" }
if ($policyRG -ne "")          { Write-Info "  Reader -> RG: $policyRG" }
if ($ContainerName -ne "")     { Write-Info "  Storage Blob Data Contributor -> Container: $ContainerName" }
Write-Info "  Log Analytics Contributor (optional)"

# ======================================================================
# ZUSAMMENFASSUNG
# ======================================================================

Write-Header "TESTERGEBNIS - ZUSAMMENFASSUNG"
Write-Host ""
Write-Host "  Subscription: $($selectedSub.Name)"
if ($null -ne $firewall)    { Write-Host "  Firewall:     $($firewall.Name)" }
if ($null -ne $policy)      { Write-Host "  Policy:       $($policy.Name)" }
if ($null -ne $storageAccount) { Write-Host "  Storage:      $($storageAccount.StorageAccountName)" }
if ($ContainerName -ne "")  { Write-Host "  Container:    $ContainerName" }
Write-Host "  Datum:        $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Host ""
Write-Host ("  PASS : {0,3}" -f $script:PassCount) -ForegroundColor Green
Write-Host ("  WARN : {0,3}" -f $script:WarnCount) -ForegroundColor Yellow
Write-Host ("  FAIL : {0,3}" -f $script:FailCount) -ForegroundColor Red
Write-Host ""

if ($script:FailCount -eq 0 -and $script:WarnCount -eq 0) {
    Write-Host "  ERGEBNIS: ALLE TESTS BESTANDEN - Deployment kann starten." -ForegroundColor Green
} elseif ($script:FailCount -eq 0) {
    Write-Host "  ERGEBNIS: BESTANDEN MIT WARNUNGEN - Bitte vor Deployment pruefen." -ForegroundColor Yellow
} else {
    Write-Host "  ERGEBNIS: FEHLER GEFUNDEN - Deployment nicht empfohlen." -ForegroundColor Red
    Write-Host ""
    Write-Host "  Fehlgeschlagene Tests:" -ForegroundColor Red
    $script:Results | Where-Object { $_.Status -eq "FAIL" } | ForEach-Object {
        Write-Host "    - $($_.Test)" -ForegroundColor Red
        if ($_.Detail -ne "") { Write-Host "      $($_.Detail)" -ForegroundColor DarkGray }
    }
}

Write-Host ""
Write-Host ("=" * 70) -ForegroundColor Cyan
Write-Host ""
