#Requires -Version 5.1
<#
.SYNOPSIS
    Richtet die komplette Azure-Infrastruktur fuer das monatliche Firewall-Backup ein.
    Einmalig pro Kunde ausfuehren.

    Erstellt:
    - Resource Group fuer Backup (z.B. EUAZ-RG-BACKUP-01)
    - Storage Account mit Soft Delete + Versionierung + Container
    - Azure Automation Account
    - System-assigned Managed Identity
    - RBAC-Rollenzuweisungen (Least Privilege)
    - Az-Module im Automation Account
    - Runbook (Upload von Runbook-FirewallBackup.ps1)
    - Monatlicher Zeitplan (1. des Monats, 02:00 UTC)
    - Automation Variables (Konfiguration)
#>

Set-StrictMode -Off
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# ======================================================================
# HILFSFUNKTIONEN
# ======================================================================

function Write-Header([string]$T) {
    Write-Host ""; Write-Host ("=" * 70) -ForegroundColor Cyan
    Write-Host "  $T" -ForegroundColor Cyan; Write-Host ("=" * 70) -ForegroundColor Cyan
}
function Write-Section([string]$T) {
    Write-Host ""; Write-Host "[ $T ]" -ForegroundColor Yellow
    Write-Host ("-" * 50) -ForegroundColor DarkGray
}
function Write-Ok([string]$M, [string]$D = "") {
    Write-Host "  [OK]   $M" -ForegroundColor Green
    if ($D) { Write-Host "         $D" -ForegroundColor DarkGray }
}
function Write-Info([string]$M) { Write-Host "  [INFO] $M" -ForegroundColor DarkCyan }
function Write-Warn([string]$M) { Write-Host "  [WARN] $M" -ForegroundColor Yellow }
function Write-Err([string]$M)  { Write-Host "  [FEHLER] $M" -ForegroundColor Red }

function Select-FromList {
    param([string]$Title, [array]$Items, [string]$DisplayProperty)
    if ($Items.Count -eq 1) { Write-Info "$Title -> $($Items[0].$DisplayProperty) (einzige Option)"; return $Items[0] }
    Write-Host ""; Write-Host "  $Title" -ForegroundColor Yellow
    for ($i = 0; $i -lt $Items.Count; $i++) { Write-Host "  [$($i+1)] $($Items[$i].$DisplayProperty)" }
    Write-Host ""
    do { $n = 0; $userInput = Read-Host "  Auswahl (1-$($Items.Count))"; $ok = [int]::TryParse($userInput,[ref]$n) -and $n -ge 1 -and $n -le $Items.Count; if (-not $ok) { Write-Host "  Ungueltig." -ForegroundColor Red } } while (-not $ok)
    return $Items[$n - 1]
}

# ======================================================================
# START
# ======================================================================

Clear-Host
Write-Header "AZURE FIREWALL BACKUP - INFRASTRUKTUR SETUP"
Write-Host "  Dieses Skript richtet alles einmalig beim Kunden ein."
Write-Host "  Datum: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"

# Az-Module pruefen
Write-Section "0. VORAUSSETZUNGEN"
foreach ($mod in @("Az.Accounts","Az.Network","Az.Storage","Az.Automation","Az.Resources","Az.OperationalInsights")) {
    if (-not (Get-Module -ListAvailable $mod)) {
        Write-Host "  Installiere $mod..." -ForegroundColor DarkCyan
        Install-Module $mod -Force -AllowClobber -Scope CurrentUser | Out-Null
    }
    Import-Module $mod -ErrorAction Stop
    Write-Ok "Modul geladen: $mod"
}

# ======================================================================
# 1. ANMELDUNG & SUBSCRIPTION
# ======================================================================

Write-Section "1. ANMELDUNG & SUBSCRIPTION"

try { $ctx = Get-AzContext; if (-not $ctx) { throw } } catch { Connect-AzAccount | Out-Null }
Write-Ok "Angemeldet" (Get-AzContext).Account.Id

$subs = Get-AzSubscription | Where-Object { $_.State -eq "Enabled" }
$sub  = Select-FromList -Title "Subscription auswaehlen:" -Items @($subs) -DisplayProperty "Name"
Set-AzContext -SubscriptionId $sub.Id | Out-Null
Write-Ok "Subscription" "$($sub.Name) | $($sub.Id)"

# ======================================================================
# 2. FIREWALL AUSWAEHLEN
# ======================================================================

Write-Section "2. FIREWALL"

$firewalls = Get-AzFirewall
$firewall  = Select-FromList -Title "Zu sichernde Firewall:" -Items @($firewalls) -DisplayProperty "Name"
Write-Ok "Firewall gewaehlt" "$($firewall.Name) | RG: $($firewall.ResourceGroupName) | $($firewall.Location)"

# Prefix aus Firewall-Name ableiten (z.B. EUAZ-AF-01 -> EUAZ)
$prefix   = ($firewall.Name -split "-")[0]
$location = $firewall.Location

Write-Info "Erkannter Prefix: $prefix | Region: $location"

# ======================================================================
# 3. NAMING
# ======================================================================

Write-Section "3. NAMEN KONFIGURIEREN"

$defaultRGBackup  = "$prefix-RG-BACKUP-01"
$defaultSAName    = ($prefix.ToLower() + "stbackup01").Substring(0, [Math]::Min(24, ($prefix.ToLower() + "stbackup01").Length))
$defaultAAName    = "$prefix-AA-BACKUP-01"
$defaultContainer = "firewall-backups"

Write-Host ""
Write-Host "  Vorgeschlagene Namen (Enter = bestaetigen):" -ForegroundColor Yellow
Write-Host ""

$rgBackupName  = (Read-Host "  Resource Group Backup    [$defaultRGBackup]").Trim()
if (-not $rgBackupName)  { $rgBackupName  = $defaultRGBackup }

$saName        = (Read-Host "  Storage Account Name     [$defaultSAName]").Trim().ToLower()
if (-not $saName)        { $saName        = $defaultSAName }
# Storage Account Name: nur a-z und 0-9, max 24 Zeichen
$saName        = ($saName -replace "[^a-z0-9]", "").Substring(0, [Math]::Min(24, ($saName -replace "[^a-z0-9]", "").Length))

$aaName        = (Read-Host "  Automation Account Name  [$defaultAAName]").Trim()
if (-not $aaName)        { $aaName        = $defaultAAName }

$containerName = (Read-Host "  Container Name           [$defaultContainer]").Trim()
if (-not $containerName) { $containerName = $defaultContainer }

Write-Host ""
Write-Ok "Konfiguration festgelegt:"
Write-Info "  Resource Group:    $rgBackupName"
Write-Info "  Storage Account:   $saName"
Write-Info "  Automation:        $aaName"
Write-Info "  Container:         $containerName"

# ======================================================================
# 4. E-MAIL KONFIGURATION
# ======================================================================

Write-Section "4. E-MAIL BENACHRICHTIGUNG"

$notifyEmail = (Read-Host "  Empfaenger-E-Mail bei Arineo [UCPI@arineo.com]").Trim()
if (-not $notifyEmail) { $notifyEmail = "UCPI@arineo.com" }

Write-Host ""
Write-Host "  Absender-Mailbox im Kunden-Tenant (z.B. it-backup@kunde.de)." -ForegroundColor Yellow
Write-Host "  Shared Mailbox reicht aus (kein Lizenzaufwand)." -ForegroundColor DarkGray
Write-Host "  (Leer lassen = E-Mail-Benachrichtigung deaktiviert)" -ForegroundColor DarkGray
Write-Host ""
$senderEmail = (Read-Host "  Absender-E-Mail-Adresse").Trim()

# ======================================================================
# 5. RESOURCE GROUP BACKUP ANLEGEN
# ======================================================================

Write-Section "5. RESOURCE GROUP"

$rgBackup = Get-AzResourceGroup -Name $rgBackupName -ErrorAction SilentlyContinue
if ($rgBackup) {
    Write-Ok "Resource Group existiert bereits" $rgBackupName
} else {
    $rgBackup = New-AzResourceGroup -Name $rgBackupName -Location $location
    Write-Ok "Resource Group erstellt" "$rgBackupName | $location"
}

# ======================================================================
# 6. STORAGE ACCOUNT
# ======================================================================

Write-Section "6. STORAGE ACCOUNT"

$sa = Get-AzStorageAccount -ResourceGroupName $rgBackupName -Name $saName -ErrorAction SilentlyContinue
if (-not $sa) {
    Write-Host "  Erstelle Storage Account..." -ForegroundColor DarkCyan
    $saParams = @{
        ResourceGroupName     = $rgBackupName
        Name                  = $saName
        Location              = $location
        SkuName               = "Standard_LRS"
        Kind                  = "StorageV2"
        EnableHttpsTrafficOnly = $true
        MinimumTlsVersion     = "TLS1_2"
        AllowBlobPublicAccess = $false
    }
    $sa = New-AzStorageAccount @saParams
    Write-Ok "Storage Account erstellt" "$saName (Standard_LRS, HTTPS-Only)"
} else {
    Write-Ok "Storage Account existiert bereits" $saName
}

# Soft Delete aktivieren (90 Tage)
# Soft Delete aktivieren (kompatibel mit aelteren Az.Storage Versionen)
try {
    Enable-AzStorageBlobDeleteRetentionPolicy -ResourceGroupName $rgBackupName -StorageAccountName $saName -RetentionDays 90 | Out-Null
    Write-Ok "Soft Delete aktiviert (90 Tage)"
} catch {
    Write-Warn "Soft Delete konnte nicht gesetzt werden: $($_.Exception.Message)"
}

# Versionierung aktivieren
try {
    Update-AzStorageBlobServiceProperty -ResourceGroupName $rgBackupName -StorageAccountName $saName -IsVersioningEnabled $true | Out-Null
    Write-Ok "Blob-Versionierung aktiviert"
} catch {
    Write-Warn "Versionierung konnte nicht gesetzt werden: $($_.Exception.Message)"
}

# Container erstellen
$ctx = $sa.Context
$container = Get-AzStorageContainer -Name $containerName -Context $ctx -ErrorAction SilentlyContinue
if (-not $container) {
    New-AzStorageContainer -Name $containerName -Context $ctx -Permission Off | Out-Null
    Write-Ok "Container erstellt" "$containerName (Private)"
} else {
    Write-Ok "Container existiert bereits" $containerName
}

# ======================================================================
# 7. AUTOMATION ACCOUNT
# ======================================================================

Write-Section "7. AUTOMATION ACCOUNT"

$aa = Get-AzAutomationAccount -ResourceGroupName $rgBackupName -Name $aaName -ErrorAction SilentlyContinue
if (-not $aa) {
    Write-Host "  Erstelle Automation Account..." -ForegroundColor DarkCyan
    $aaParams = @{
        ResourceGroupName    = $rgBackupName
        Name                 = $aaName
        Location             = $location
        AssignSystemIdentity = $true
    }
    $aa = New-AzAutomationAccount @aaParams
    Write-Ok "Automation Account erstellt" "$aaName"
} else {
    Write-Ok "Automation Account existiert bereits" $aaName
}

# Managed Identity aktivieren (falls noch nicht)
if (-not $aa.Identity) {
    Set-AzAutomationAccount -ResourceGroupName $rgBackupName -Name $aaName -AssignSystemIdentity | Out-Null
}

# Object ID der Managed Identity
$aa = Get-AzAutomationAccount -ResourceGroupName $rgBackupName -Name $aaName
$miObjectId = $aa.Identity.PrincipalId
if (-not $miObjectId) {
    Write-Err "Managed Identity hat keine PrincipalId - RBAC-Zuweisung nicht moeglich."
    Write-Info "Bitte Automation Account im Portal pruefen und Skript neu starten."
    exit 1
}
Write-Ok "Managed Identity aktiv" "Object ID: $miObjectId"

# Warten bis Managed Identity in Azure AD repliziert ist
Write-Host "  Warte 30 Sekunden auf Azure AD Replikation..." -ForegroundColor DarkCyan
Start-Sleep -Seconds 30

# ======================================================================
# 8. RBAC ROLLENZUWEISUNGEN
# ======================================================================

Write-Section "8. RBAC BERECHTIGUNGEN (Least Privilege)"

function Set-RoleIfMissing([string]$Role, [string]$Scope) {
    $existing = Get-AzRoleAssignment -ObjectId $miObjectId -RoleDefinitionName $Role -Scope $Scope -ErrorAction SilentlyContinue
    if (-not $existing) {
        New-AzRoleAssignment -ObjectId $miObjectId -RoleDefinitionName $Role -Scope $Scope -PrincipalType ServicePrincipal | Out-Null
        Write-Ok "Rolle zugewiesen" "$Role"
        Write-Info "  Scope: $Scope"
    } else {
        Write-Ok "Rolle bereits vorhanden" "$Role"
    }
}

# Reader auf Firewall Resource Group
$fwRGScope = "/subscriptions/$($sub.Id)/resourceGroups/$($firewall.ResourceGroupName)"
Set-RoleIfMissing -Role "Reader" -Scope $fwRGScope

# Storage Blob Data Contributor auf Container
$containerScope = "/subscriptions/$($sub.Id)/resourceGroups/$rgBackupName/providers/Microsoft.Storage/storageAccounts/$saName/blobServices/default/containers/$containerName"
Set-RoleIfMissing -Role "Storage Blob Data Contributor" -Scope $containerScope

# Falls Policy in eigener RG
if ($firewall.FirewallPolicy) {
    $policyRG = ($firewall.FirewallPolicy.Id -split "/")[4]
    if ($policyRG -ne $firewall.ResourceGroupName) {
        $policyRGScope = "/subscriptions/$($sub.Id)/resourceGroups/$policyRG"
        Set-RoleIfMissing -Role "Reader" -Scope $policyRGScope
    }
}

# ======================================================================
# 8b. GRAPH API - MAIL.SEND BERECHTIGUNG
# ======================================================================

Write-Section "8b. GRAPH API - MAIL.SEND BERECHTIGUNG"

if ($senderEmail -ne "") {
    Write-Host "  Weise Managed Identity Mail.Send Berechtigung zu..." -ForegroundColor DarkCyan
    try {
        $tokenObj   = Get-AzAccessToken -ResourceUrl "https://graph.microsoft.com" -ErrorAction Stop
        $graphToken = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($tokenObj.Token))
        $gHeaders   = @{ Authorization = "Bearer $graphToken"; "Content-Type" = "application/json" }

        # Microsoft Graph Service Principal (feste App-ID)
        $graphSPResult = Invoke-RestMethod -Uri "https://graph.microsoft.com/v1.0/servicePrincipals?`$filter=appId eq '00000003-0000-0000-c000-000000000000'&`$select=id,appRoles" -Headers $gHeaders -ErrorAction Stop
        $graphSPId    = $graphSPResult.value[0].id
        $mailSendRole = $graphSPResult.value[0].appRoles | Where-Object { $_.value -eq "Mail.Send" }

        # Pruefen ob bereits zugewiesen
        $existingAssign  = Invoke-RestMethod -Uri "https://graph.microsoft.com/v1.0/servicePrincipals/$miObjectId/appRoleAssignments" -Headers $gHeaders -ErrorAction Stop
        $alreadyAssigned = $existingAssign.value | Where-Object { $_.appRoleId -eq $mailSendRole.id -and $_.resourceId -eq $graphSPId }

        if (-not $alreadyAssigned) {
            $assignBody = @{
                principalId = $miObjectId
                resourceId  = $graphSPId
                appRoleId   = $mailSendRole.id
            } | ConvertTo-Json
            Invoke-RestMethod -Uri "https://graph.microsoft.com/v1.0/servicePrincipals/$miObjectId/appRoleAssignments" -Method Post -Headers $gHeaders -Body $assignBody | Out-Null
            Write-Ok "Mail.Send zugewiesen" "Managed Identity kann ueber Exchange Online senden"
        } else {
            Write-Ok "Mail.Send bereits vorhanden"
        }

        # ApplicationAccessPolicy: Managed Identity auf Absender-Mailbox beschraenken
        Write-Host ""
        Write-Host "  Hinweis: Mail.Send erlaubt Senden als jede Mailbox im Tenant." -ForegroundColor Yellow
        Write-Host "  Empfehlung: ApplicationAccessPolicy in Exchange Online setzen." -ForegroundColor Yellow
        Write-Host "  Befehl (Exchange Online Admin Shell):" -ForegroundColor DarkGray
        Write-Host "    New-ApplicationAccessPolicy -AppId <MI-AppId> -PolicyScopeGroupId $senderEmail -AccessRight RestrictAccess -Description 'FW-Backup'" -ForegroundColor DarkGray
        Write-Host "  Die AppId der Managed Identity findet sich unter:" -ForegroundColor DarkGray
        Write-Host "  Azure AD -> Enterprise Applications -> $aaName" -ForegroundColor DarkGray

    } catch {
        Write-Warn "Mail.Send konnte nicht automatisch gesetzt werden: $($_.Exception.Message)"
        Write-Info "Manuell: Azure Portal -> Azure AD -> Enterprise Applications -> $aaName -> Permissions -> Add Permission"
    }
} else {
    Write-Info "Kein Absender konfiguriert - Mail.Send wird nicht gesetzt."
}

# ======================================================================
# 9. AZ-MODULE IM AUTOMATION ACCOUNT IMPORTIEREN
# ======================================================================

Write-Section "9. AZ-MODULE (Automation Account)"

$modulesToImport = @("Az.Accounts","Az.Network","Az.Storage","Az.Resources")
foreach ($modName in $modulesToImport) {
    $existing = Get-AzAutomationModule -ResourceGroupName $rgBackupName -AutomationAccountName $aaName -Name $modName -ErrorAction SilentlyContinue
    if ($existing -and $existing.ProvisioningState -eq "Succeeded") {
        Write-Ok "Modul bereits vorhanden" $modName
    } else {
        Write-Host "  Importiere $modName in Automation Account..." -ForegroundColor DarkCyan
        $gallery = Find-Module -Name $modName -Repository PSGallery
        $modParams = @{
            ResourceGroupName     = $rgBackupName
            AutomationAccountName = $aaName
            Name                  = $modName
            ContentLinkUri        = "https://www.powershellgallery.com/api/v2/package/$modName/$($gallery.Version)"
        }
        New-AzAutomationModule @modParams | Out-Null
        Write-Ok "Modul Import gestartet" "$modName v$($gallery.Version) (laeuft im Hintergrund)"
    }
}
Write-Warn "Module-Import kann 10-20 Min dauern. Runbook erst danach starten."

# ======================================================================
# 10. RUNBOOK HOCHLADEN
# ======================================================================

Write-Section "10. RUNBOOK"

$runbookName = "Backup-AzureFirewallConfig"
$runbookFile = Join-Path $PSScriptRoot "Runbook-FirewallBackup.ps1"

if (-not (Test-Path $runbookFile)) {
    Write-Err "Runbook-FirewallBackup.ps1 nicht gefunden neben diesem Skript!"
    Write-Info "Erwartet unter: $runbookFile"
} else {
    $existing = Get-AzAutomationRunbook -ResourceGroupName $rgBackupName -AutomationAccountName $aaName -Name $runbookName -ErrorAction SilentlyContinue
    if ($existing) {
        Write-Host "  Aktualisiere Runbook..." -ForegroundColor DarkCyan
        $rbParams = @{ ResourceGroupName = $rgBackupName; AutomationAccountName = $aaName; Name = $runbookName; Path = $runbookFile; Type = "PowerShell"; Force = $true }
        Import-AzAutomationRunbook @rbParams | Out-Null
    } else {
        $rbParams = @{ ResourceGroupName = $rgBackupName; AutomationAccountName = $aaName; Name = $runbookName; Path = $runbookFile; Type = "PowerShell" }
        Import-AzAutomationRunbook @rbParams | Out-Null
    }
    $pubParams = @{ ResourceGroupName = $rgBackupName; AutomationAccountName = $aaName; Name = $runbookName }
    Publish-AzAutomationRunbook @pubParams | Out-Null
    Write-Ok "Runbook hochgeladen und publiziert" $runbookName
}

# ======================================================================
# 11. AUTOMATION VARIABLES
# ======================================================================

Write-Section "11. KONFIGURATION (Automation Variables)"

function Set-AutomationVar([string]$Name, [string]$Value, [bool]$Encrypted = $false) {
    $existing = Get-AzAutomationVariable -ResourceGroupName $rgBackupName -AutomationAccountName $aaName -Name $Name -ErrorAction SilentlyContinue
    $params = @{
        ResourceGroupName     = $rgBackupName
        AutomationAccountName = $aaName
        Name                  = $Name
        Value                 = $Value
        Encrypted             = $Encrypted
    }
    if ($existing) { Set-AzAutomationVariable @params | Out-Null }
    else           { New-AzAutomationVariable @params | Out-Null }
    $display = if ($Encrypted) { "***" } else { $Value }
    Write-Ok "Variable gesetzt: $Name" $display
}

Set-AutomationVar "FW-Backup-SubscriptionId"      $sub.Id
Set-AutomationVar "FW-Backup-FirewallName"         $firewall.Name
Set-AutomationVar "FW-Backup-FirewallRG"           $firewall.ResourceGroupName
Set-AutomationVar "FW-Backup-StorageAccount"       $saName
Set-AutomationVar "FW-Backup-StorageRG"            $rgBackupName
Set-AutomationVar "FW-Backup-ContainerName"        $containerName
Set-AutomationVar "FW-Backup-NotificationEmail"    $notifyEmail
if ($senderEmail -ne "") {
    Set-AutomationVar "FW-Backup-SenderEmail" $senderEmail
}

# ======================================================================
# 12. MONATLICHER ZEITPLAN
# ======================================================================

Write-Section "12. ZEITPLAN (Monatlich)"

$scheduleName = "Monthly-FirewallBackup"
$scheduleStart = Get-Date -Day 1 -Hour 2 -Minute 0 -Second 0 -Millisecond 0
if ($scheduleStart -le (Get-Date)) { $scheduleStart = $scheduleStart.AddMonths(1) }

$existingSchedule = Get-AzAutomationSchedule -ResourceGroupName $rgBackupName -AutomationAccountName $aaName -Name $scheduleName -ErrorAction SilentlyContinue
if (-not $existingSchedule) {
    # MonthInterval versuchen, bei aelteren Modulen auf WeekInterval 4 fallback
    $created = $false
    try {
        $schedParams = @{
            ResourceGroupName     = $rgBackupName
            AutomationAccountName = $aaName
            Name                  = $scheduleName
            StartTime             = $scheduleStart
            MonthInterval         = 1
            TimeZone              = "UTC"
        }
        New-AzAutomationSchedule @schedParams | Out-Null
        $created = $true
        Write-Ok "Zeitplan erstellt" "Monatlich (alle 4 Wochen) um 02:00 UTC"
    } catch {
        $schedParams2 = @{
            ResourceGroupName     = $rgBackupName
            AutomationAccountName = $aaName
            Name                  = $scheduleName
            StartTime             = $scheduleStart
            WeekInterval          = 4
            DaysOfWeek            = @("Wednesday")
            TimeZone              = "UTC"
        }
        New-AzAutomationSchedule @schedParams2 | Out-Null
        $created = $true
        Write-Ok "Zeitplan erstellt" "Alle 4 Wochen um 02:00 UTC (Fallback)"
    }
    if (-not $created) { Write-Warn "Zeitplan konnte nicht erstellt werden" }
} else {
    Write-Ok "Zeitplan existiert bereits" $scheduleName
}

# Zeitplan mit Runbook verknuepfen
$existingLink = Get-AzAutomationScheduledRunbook -ResourceGroupName $rgBackupName -AutomationAccountName $aaName -RunbookName $runbookName -ErrorAction SilentlyContinue
if (-not $existingLink) {
    $linkParams = @{
        ResourceGroupName     = $rgBackupName
        AutomationAccountName = $aaName
        RunbookName           = $runbookName
        ScheduleName          = $scheduleName
    }
    Register-AzAutomationScheduledRunbook @linkParams | Out-Null
    Write-Ok "Runbook mit Zeitplan verknuepft"
} else {
    Write-Ok "Zeitplan-Verknuepfung bereits vorhanden"
}

# ======================================================================
# ZUSAMMENFASSUNG
# ======================================================================

Write-Header "SETUP ABGESCHLOSSEN"
Write-Host ""
Write-Host "  Kunde/Firewall:    $($firewall.Name)" -ForegroundColor White
Write-Host "  Subscription:      $($sub.Name)" -ForegroundColor White
Write-Host "  Resource Group:    $rgBackupName" -ForegroundColor White
Write-Host "  Storage Account:   $saName" -ForegroundColor White
Write-Host "  Container:         $containerName" -ForegroundColor White
Write-Host "  Automation:        $aaName" -ForegroundColor White
Write-Host "  Runbook:           $runbookName" -ForegroundColor White
Write-Host "  Zeitplan:          Monatlich am 1. um 02:00 UTC" -ForegroundColor White
Write-Host "  E-Mail Absender:   $(if ($senderEmail) { $senderEmail } else { '(deaktiviert)' })" -ForegroundColor White
Write-Host "  E-Mail Empfaenger: $notifyEmail" -ForegroundColor White
Write-Host ""
Write-Host ("=" * 70) -ForegroundColor Cyan
Write-Host ""
Write-Host "  NAECHSTE SCHRITTE:" -ForegroundColor Yellow
Write-Host "  1. Warten bis Az-Module importiert sind (10-20 Min)"
Write-Host "  2. Manuellen Test-Run starten:"
Write-Host "     Azure Portal -> Automation Accounts -> $aaName"
Write-Host "     -> Runbooks -> $runbookName -> Starten"
Write-Host "  3. Output-Log pruefen"
Write-Host ""
Write-Host ("=" * 70) -ForegroundColor Cyan

Write-Host ""
Write-Host "  Portal-Pfad zum Automation Account:" -ForegroundColor Yellow
Write-Host "  portal.azure.com -> Suche: $aaName" -ForegroundColor White
Write-Host "  Oder: Alle Ressourcen -> $rgBackupName -> $aaName" -ForegroundColor White
