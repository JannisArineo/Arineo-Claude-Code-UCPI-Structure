#Requires -Version 5.1
<#
.SYNOPSIS
    Weist der Managed Identity des Automation Accounts die Mail.Send Berechtigung zu.
    Einmalig pro Kunde ausfuehren. Benoetigt Global Admin im Kunden-Tenant.

.EXAMPLE
    .\Grant-MailSendPermission.ps1
    .\Grant-MailSendPermission.ps1 -AutomationAccountName "EUAZ-AA-BACKUP-01"
#>

param(
    [string]$AutomationAccountName = ""
)

Set-StrictMode -Off
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Write-Ok([string]$M)   { Write-Host "  [OK]   $M" -ForegroundColor Green }
function Write-Err([string]$M)  { Write-Host "  [FEHLER] $M" -ForegroundColor Red }
function Write-Info([string]$M) { Write-Host "  [INFO] $M" -ForegroundColor DarkCyan }

Write-Host ""
Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host "  MAIL.SEND BERECHTIGUNG - MANAGED IDENTITY" -ForegroundColor Cyan
Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host ""

# ======================================================================
# 1. MODUL
# ======================================================================

Write-Host "  Lade Az.Accounts..." -ForegroundColor DarkCyan
try {
    Import-Module Az.Accounts -ErrorAction Stop
    Write-Ok "Az.Accounts geladen"
} catch {
    Write-Err "Az.Accounts konnte nicht geladen werden: $($_.Exception.Message)"
    exit 1
}

# ======================================================================
# 2. LOGIN
# ======================================================================

Write-Host ""
Write-Host "  Azure Login (Device Code)..." -ForegroundColor DarkCyan
Write-Host "  -> Browser oeffnen, Code eingeben, mit Global Admin einloggen" -ForegroundColor Yellow
Write-Host ""

try {
    $account = Connect-AzAccount -DeviceCode -ErrorAction Stop
    Write-Ok "Eingeloggt als: $($account.Context.Account.Id)"
} catch {
    Write-Err "Login fehlgeschlagen: $($_.Exception.Message)"
    exit 1
}

# ======================================================================
# 3. SUBSCRIPTION AUSWAEHLEN
# ======================================================================

Write-Host ""
$subs = @(Get-AzSubscription | Where-Object { $_.State -eq "Enabled" })

if ($subs.Count -eq 0) {
    Write-Err "Keine aktiven Subscriptions gefunden."
    exit 1
} elseif ($subs.Count -eq 1) {
    Set-AzContext -SubscriptionId $subs[0].Id | Out-Null
    Write-Ok "Subscription: $($subs[0].Name)"
} else {
    Write-Host "  Subscription auswaehlen:" -ForegroundColor Yellow
    for ($i = 0; $i -lt $subs.Count; $i++) {
        Write-Host "  [$($i+1)] $($subs[$i].Name)"
    }
    Write-Host ""
    do {
        $n = 0
        $input = Read-Host "  Auswahl (1-$($subs.Count))"
        $ok = [int]::TryParse($input, [ref]$n) -and $n -ge 1 -and $n -le $subs.Count
        if (-not $ok) { Write-Host "  Ungueltige Eingabe." -ForegroundColor Red }
    } while (-not $ok)
    Set-AzContext -SubscriptionId $subs[$n - 1].Id | Out-Null
    Write-Ok "Subscription: $($subs[$n - 1].Name)"
}

# ======================================================================
# 4. AUTOMATION ACCOUNT NAME
# ======================================================================

Write-Host ""
if (-not $AutomationAccountName) {
    $AutomationAccountName = (Read-Host "  Automation Account Name (z.B. EUAZ-AA-BACKUP-01)").Trim()
}
if (-not $AutomationAccountName) {
    Write-Err "Kein Automation Account Name angegeben."
    exit 1
}
Write-Ok "Automation Account: $AutomationAccountName"

# ======================================================================
# 5. MAIL.SEND ZUWEISEN
# ======================================================================

Write-Host ""
Write-Host "  Weise Mail.Send zu..." -ForegroundColor DarkCyan

try {
    $tokenObj = Get-AzAccessToken -ResourceUrl "https://graph.microsoft.com" -ErrorAction Stop
    $token    = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($tokenObj.Token))
    $headers  = @{ Authorization = "Bearer $token"; "Content-Type" = "application/json" }

    # Managed Identity Service Principal
    $miResult = Invoke-RestMethod -Uri "https://graph.microsoft.com/v1.0/servicePrincipals?`$filter=displayName eq '$AutomationAccountName'" -Headers $headers -ErrorAction Stop
    $miSP     = $miResult.value[0]
    if (-not $miSP) {
        Write-Err "Service Principal '$AutomationAccountName' nicht gefunden."
        exit 1
    }
    Write-Ok "Managed Identity gefunden: $($miSP.id)"

    # Microsoft Graph Service Principal
    $graphResult    = Invoke-RestMethod -Uri "https://graph.microsoft.com/v1.0/servicePrincipals?`$filter=appId eq '00000003-0000-0000-c000-000000000000'&`$select=id,appRoles" -Headers $headers -ErrorAction Stop
    $graphSP        = $graphResult.value[0]
    $mailSendRoleId = ($graphSP.appRoles | Where-Object { $_.value -eq "Mail.Send" }).id

    # Pruefen ob bereits vorhanden
    $existing = (Invoke-RestMethod -Uri "https://graph.microsoft.com/v1.0/servicePrincipals/$($miSP.id)/appRoleAssignments" -Headers $headers).value
    if ($existing | Where-Object { $_.appRoleId -eq $mailSendRoleId }) {
        Write-Ok "Mail.Send ist bereits zugewiesen - nichts zu tun."
        exit 0
    }

    # Zuweisen
    $body   = @{ principalId = $miSP.id; resourceId = $graphSP.id; appRoleId = $mailSendRoleId } | ConvertTo-Json
    $result = Invoke-RestMethod -Uri "https://graph.microsoft.com/v1.0/servicePrincipals/$($miSP.id)/appRoleAssignments" -Method Post -Headers $headers -Body $body -ErrorAction Stop

    Write-Ok "Mail.Send erfolgreich zugewiesen"
    Write-Info "  Der Automation Account darf jetzt E-Mails ueber Exchange Online versenden."

} catch {
    Write-Err "Fehler: $($_.Exception.Message)"
    Write-Host ""
    Write-Host "  Moegliche Ursachen:" -ForegroundColor Yellow
    Write-Host "  - Account hat keine Global Admin / Privileged Role Admin Rolle" -ForegroundColor DarkGray
    Write-Host "  - Falscher Tenant eingeloggt" -ForegroundColor DarkGray
    exit 1
}

Write-Host ""
Write-Host ("=" * 60) -ForegroundColor Cyan
Write-Host ""
