#Requires -Version 7
<#
.SYNOPSIS
    Loescht per Entra Connect synced Lab-Objekte (User, Gruppen, CA-Policies) fuer einen Kunden.

.BESCHREIBUNG
    Laeuft NUR gegen den Entra-ID-Tenant, in dem die aktuelle az-Session eingeloggt ist.
    Bei entkoppelten Laeufen (Entra Connect synct in einen ANDEREN Tenant als den ARM-Tenant,
    z.B. Playground statt Kunde) muss VORHER per 'az login --tenant <ziel-tenant>' in den
    richtigen Tenant gewechselt werden - dieses Skript wechselt den Tenant nicht selbst.

    Getrennt von der Azure-Ressourcen-Loeschung (siehe teardown-resourcegroup.ps1), weil
    ARM-Tenant und Entra-Sync-Ziel-Tenant unterschiedlich sein koennen.
#>
param(
    [Parameter(Mandatory)] [string] $CustomerName,
    [string] $DomainName
)

# ── Lokale AD-Domain ermitteln: entweder direkt uebergeben, sonst aus Parameterdatei lesen ──
if (-not $DomainName) {
    $paramFile = Get-ChildItem "$PSScriptRoot/bicep/parameters/generated/*.json" -ErrorAction SilentlyContinue |
        Where-Object {
            $p = Get-Content $_.FullName -Raw | ConvertFrom-Json
            $p.parameters.customerName.value -eq $CustomerName
        } | Select-Object -First 1

    if (-not $paramFile) {
        Write-Error "Keine Parameterdatei fuer customerName '$CustomerName' gefunden. Entweder Datei anlegen oder -DomainName direkt angeben."
        exit 1
    }
    $DomainName = (Get-Content $paramFile.FullName -Raw | ConvertFrom-Json).parameters.domainName.value
    Write-Host "Domain aus Parameterdatei '$($paramFile.Name)': $DomainName"
}

$dcSuffix = 'DC=' + ($DomainName -split '\.' -join ',DC=')

# ── Sicherheitsabfrage: ist die aktuelle az-Session wirklich im richtigen Tenant? ──────────
$currentAccount = az account show --query "{TenantId:tenantId, User:user.name}" -o json 2>$null | ConvertFrom-Json
if (-not $currentAccount) {
    Write-Error "Keine aktive az-Session gefunden. Erst 'az login --tenant <ziel-tenant>' ausfuehren."
    exit 1
}

Write-Host ""
Write-Host "=== Entra-Cleanup fuer '$CustomerName' (Domain: $DomainName) ===" -ForegroundColor Red
Write-Host "Aktuell eingeloggter Tenant: $($currentAccount.TenantId)"
Write-Host "Aktueller User:              $($currentAccount.User)"
Write-Host ""
Write-Host "Dieses Skript loescht NUR in DIESEM Tenant - stelle sicher, dass das der Tenant ist," -ForegroundColor Yellow
Write-Host "in den Entra Connect fuer dieses Lab tatsaechlich gesynct hat (z.B. Playground, nicht Kunde)." -ForegroundColor Yellow
$tenantConfirm = Read-Host "Weitermachen mit diesem Tenant? (y/n)"
if ($tenantConfirm -notmatch '^[yY]$') {
    Write-Host "Abgebrochen - bitte erst 'az login --tenant <richtiger-tenant>' ausfuehren." -ForegroundColor Yellow
    exit 0
}

# ── Betroffene Objekte ermitteln ───────────────────────────────────────────────────────────
$syncedJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/users?`$filter=onPremisesSyncEnabled eq true&`$select=id,userPrincipalName,onPremisesDistinguishedName" -o json 2>$null
if ($LASTEXITCODE -ne 0) {
    Write-Error "Synced User konnten nicht gelesen werden (az rest ExitCode $LASTEXITCODE)."
    exit 1
}
$usersToDelete = (($syncedJson | ConvertFrom-Json).value) |
    Where-Object { $_.onPremisesDistinguishedName -and $_.onPremisesDistinguishedName -like "*$dcSuffix" }

$groupName = "LAB-Users-$CustomerName"
$adminGroupName = "LAB-Admins-$CustomerName"
$groupsJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/groups?`$filter=displayName eq '$groupName' or displayName eq '$adminGroupName'&`$select=id,displayName" -o json 2>$null
$groupsToDelete = if ($LASTEXITCODE -eq 0 -and $groupsJson) { ($groupsJson | ConvertFrom-Json).value } else { @() }

$caPoliciesJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/identity/conditionalAccess/policies?`$select=id,displayName" -o json 2>$null
$caPoliciesToDelete = @()
if ($LASTEXITCODE -eq 0 -and $caPoliciesJson) {
    $caPoliciesToDelete = (($caPoliciesJson | ConvertFrom-Json).value) |
        Where-Object { $_.displayName -like "*($CustomerName)*" -or $_.displayName -like "*fuer $CustomerName Testuser*" }
}

Write-Host ""
Write-Host "Folgendes wird geloescht:" -ForegroundColor Red
if ($usersToDelete.Count -gt 0) {
    Write-Host "  $($usersToDelete.Count) synced User-Objekte (Domain: $dcSuffix):"
    foreach ($u in $usersToDelete) { Write-Host "    - $($u.userPrincipalName)" }
}
else {
    Write-Host "  Keine synced User fuer Domain '$dcSuffix' gefunden."
}
foreach ($g in $groupsToDelete) { Write-Host "  Entra-Gruppe '$($g.displayName)'" }
if ($caPoliciesToDelete.Count -gt 0) {
    Write-Host "  $($caPoliciesToDelete.Count) Conditional-Access-Policies fuer $CustomerName :"
    foreach ($p in $caPoliciesToDelete) { Write-Host "    - $($p.displayName)" }
}

if ($usersToDelete.Count -eq 0 -and $groupsToDelete.Count -eq 0 -and $caPoliciesToDelete.Count -eq 0) {
    Write-Host ""
    Write-Host "Nichts zu tun." -ForegroundColor Green
    exit 0
}

Write-Host ""
$confirm = Read-Host "Bestaetigung: Gib den Kundennamen ein um fortzufahren [$CustomerName]"
if ($confirm -ne $CustomerName) {
    Write-Host "Abgebrochen." -ForegroundColor Yellow
    exit 0
}

if ($caPoliciesToDelete.Count -gt 0) {
    Write-Host "Loesche $($caPoliciesToDelete.Count) Conditional-Access-Policies ..." -ForegroundColor Red
    foreach ($p in $caPoliciesToDelete) {
        az rest --method delete --uri "https://graph.microsoft.com/v1.0/identity/conditionalAccess/policies/$($p.id)" 2>$null
        if ($LASTEXITCODE -eq 0) { Write-Host "  geloescht: $($p.displayName)" -ForegroundColor Green }
        else { Write-Host "  FEHLER beim Loeschen: $($p.displayName)" -ForegroundColor Red }
    }
}

if ($usersToDelete.Count -gt 0) {
    Write-Host "Loesche $($usersToDelete.Count) User-Objekte ..." -ForegroundColor Red
    foreach ($u in $usersToDelete) {
        az rest --method delete --uri "https://graph.microsoft.com/v1.0/users/$($u.id)" 2>$null
        if ($LASTEXITCODE -eq 0) { Write-Host "  geloescht: $($u.userPrincipalName)" -ForegroundColor Green }
        else { Write-Host "  FEHLER beim Loeschen: $($u.userPrincipalName)" -ForegroundColor Red }
    }
}

foreach ($g in $groupsToDelete) {
    az rest --method delete --uri "https://graph.microsoft.com/v1.0/groups/$($g.id)" 2>$null
    if ($LASTEXITCODE -eq 0) { Write-Host "Entra-Gruppe '$($g.displayName)' geloescht." -ForegroundColor Green }
    else { Write-Host "FEHLER beim Loeschen der Gruppe '$($g.displayName)'." -ForegroundColor Red }
}

Write-Host "Entra-Cleanup abgeschlossen." -ForegroundColor Green
