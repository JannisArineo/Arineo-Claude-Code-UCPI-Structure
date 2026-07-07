param(
    [Parameter(Mandatory)] [string] $CustomerName
)

$resourceGroupName = "rg-hybrid-lab-$CustomerName"
$subscriptionId    = 'f2acec2a-69b8-4c63-9224-b98bcd390f62'

az account set --subscription $subscriptionId

Write-Host "=== Teardown: $resourceGroupName ===" -ForegroundColor Red
Write-Host "Pruefe ob Resource Group existiert..."

$rg = az group show --name $resourceGroupName --output json 2>$null | ConvertFrom-Json
if (-not $rg) {
    Write-Host "Resource Group '$resourceGroupName' nicht gefunden. Nichts zu loeschen." -ForegroundColor Yellow
    exit 0
}

# ── Zugehoerige Parameterdatei suchen, um die lokale AD-Domain zu ermitteln ────
$paramFile = Get-ChildItem "$PSScriptRoot/bicep/parameters/generated/*.json" -ErrorAction SilentlyContinue |
    Where-Object {
        $p = Get-Content $_.FullName -Raw | ConvertFrom-Json
        $p.parameters.customerName.value -eq $CustomerName
    } | Select-Object -First 1

$dcSuffix = $null
$kvLocation = 'westeurope'
if ($paramFile) {
    $paramValues = (Get-Content $paramFile.FullName -Raw | ConvertFrom-Json).parameters
    $domainName = $paramValues.domainName.value
    $dcSuffix = 'DC=' + ($domainName -split '\.' -join ',DC=')
    if ($paramValues.location.value) { $kvLocation = $paramValues.location.value }
    Write-Host "Zugehoerige lokale AD-Domain: $domainName (Parameterdatei: $($paramFile.Name))"
}
else {
    Write-Host "Keine passende Parameterdatei fuer customerName '$CustomerName' gefunden - Entra-User-Cleanup wird uebersprungen." -ForegroundColor Yellow
}

# KeyVault-Name enthaelt einen Bicep-seitigen uniqueString()-Hash (siehe keyvault.bicep) und
# laesst sich daher nicht zuverlaessig nachrechnen. Reihenfolge: 1) live aus der noch
# existierenden RG abfragen (am zuverlaessigsten), 2) von deploy.ps1 persistierter Name,
# 3) alte Truncation-Logik als letzter Fallback fuer Deployments von vor diesem Fix.
$kvNameStateFile = "$PSScriptRoot/bicep/parameters/generated/$CustomerName.keyvault-name.txt"
$kvName = az resource list -g $resourceGroupName --resource-type "Microsoft.KeyVault/vaults" --query "[0].name" -o tsv 2>$null
if (-not $kvName -and (Test-Path $kvNameStateFile)) {
    $kvName = (Get-Content $kvNameStateFile -Raw).Trim()
}
if (-not $kvName) {
    $kvName = 'kv-' + $CustomerName.Substring(0, [Math]::Min(14, $CustomerName.Length)) + '-lab'
    Write-Host "Kein KeyVault in der RG gefunden und kein persistierter Name vorhanden - verwende Legacy-Namensschema als Rateversuch: $kvName" -ForegroundColor Yellow
}

# ── Per Sync erstellte Entra-User fuer genau diese Domain ermitteln ───────────
$entraUsersToDelete = @()
if ($dcSuffix) {
    $syncedJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/users?`$filter=onPremisesSyncEnabled eq true&`$select=id,userPrincipalName,onPremisesDistinguishedName" -o json 2>$null
    if ($LASTEXITCODE -eq 0 -and $syncedJson) {
        $entraUsersToDelete = (($syncedJson | ConvertFrom-Json).value) |
            Where-Object { $_.onPremisesDistinguishedName -and $_.onPremisesDistinguishedName -like "*$dcSuffix" }
    }
}

# ── Zugehoerige Lab-Gruppe und CA-Policies (scripts/05-configure-ca.ps1) ermitteln ─
$groupName = "LAB-Users-$CustomerName"
$groupToDelete = az rest --method get --uri "https://graph.microsoft.com/v1.0/groups?`$filter=displayName eq '$groupName'&`$select=id,displayName" -o json 2>$null
$groupToDelete = if ($LASTEXITCODE -eq 0 -and $groupToDelete) { ($groupToDelete | ConvertFrom-Json).value | Select-Object -First 1 } else { $null }

$caPoliciesJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/identity/conditionalAccess/policies?`$select=id,displayName" -o json 2>$null
$caPoliciesToDelete = @()
if ($LASTEXITCODE -eq 0 -and $caPoliciesJson) {
    $caPoliciesToDelete = (($caPoliciesJson | ConvertFrom-Json).value) |
        Where-Object { $_.displayName -like "*($CustomerName)*" -or $_.displayName -like "*fuer $CustomerName Testuser*" }
}

Write-Host ""
Write-Host "ACHTUNG: Folgendes wird unwiderruflich geloescht:" -ForegroundColor Red
Write-Host "  Resource Group: $resourceGroupName"
Write-Host "  Alle VMs, Disks, NICs, VNets, NSGs, KeyVaults darin"
Write-Host "  KeyVault '$kvName' wird danach zusaetzlich purged (Name sonst dauerhaft blockiert)"
if ($entraUsersToDelete.Count -gt 0) {
    Write-Host "  $($entraUsersToDelete.Count) per Sync erstellte Entra-User-Objekte (Domain: $dcSuffix):"
    foreach ($u in $entraUsersToDelete) { Write-Host "    - $($u.userPrincipalName)" }
}
elseif ($dcSuffix) {
    Write-Host "  Keine per Sync erstellten Entra-User fuer Domain '$dcSuffix' gefunden."
}
if ($groupToDelete) {
    Write-Host "  Entra-Gruppe '$($groupToDelete.displayName)'"
}
if ($caPoliciesToDelete.Count -gt 0) {
    Write-Host "  $($caPoliciesToDelete.Count) Conditional-Access-Policies fuer $CustomerName :"
    foreach ($p in $caPoliciesToDelete) { Write-Host "    - $($p.displayName)" }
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
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  geloescht: $($p.displayName)" -ForegroundColor Green
        }
        else {
            Write-Host "  FEHLER beim Loeschen: $($p.displayName)" -ForegroundColor Red
        }
    }
}

if ($entraUsersToDelete.Count -gt 0) {
    Write-Host "Loesche $($entraUsersToDelete.Count) Entra-User-Objekte ..." -ForegroundColor Red
    foreach ($u in $entraUsersToDelete) {
        az rest --method delete --uri "https://graph.microsoft.com/v1.0/users/$($u.id)" 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  geloescht: $($u.userPrincipalName)" -ForegroundColor Green
        }
        else {
            Write-Host "  FEHLER beim Loeschen: $($u.userPrincipalName)" -ForegroundColor Red
        }
    }
}

if ($groupToDelete) {
    az rest --method delete --uri "https://graph.microsoft.com/v1.0/groups/$($groupToDelete.id)" 2>$null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "Entra-Gruppe '$($groupToDelete.displayName)' geloescht." -ForegroundColor Green
    }
    else {
        Write-Host "FEHLER beim Loeschen der Gruppe '$($groupToDelete.displayName)'." -ForegroundColor Red
    }
}

Write-Host "Loesche Resource Group $resourceGroupName ..." -ForegroundColor Red
az group delete --name $resourceGroupName --yes --no-wait

Write-Host "Warte auf Soft-Delete des KeyVault '$kvName', um ihn zu purgen ..." -ForegroundColor Gray
$sw = [System.Diagnostics.Stopwatch]::StartNew()
$purged = $false
while ($sw.Elapsed.TotalMinutes -lt 10) {
    $deleted = az keyvault list-deleted --query "[?name=='$kvName']" -o json 2>$null | ConvertFrom-Json
    if ($deleted -and $deleted.Count -gt 0) {
        az keyvault purge --name $kvName --location $kvLocation 2>$null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "KeyVault '$kvName' geloescht und geleert (purged)." -ForegroundColor Green
        }
        else {
            Write-Host "KeyVault '$kvName' konnte nicht gepurged werden - manuell pruefen." -ForegroundColor Red
        }
        $purged = $true
        break
    }
    Start-Sleep -Seconds 15
}
if (-not $purged) {
    Write-Host "KeyVault '$kvName' ist nach 10 Min noch nicht im Soft-Delete-Status. Spaeter manuell purgen mit:" -ForegroundColor Yellow
    Write-Host "  az keyvault purge --name $kvName --location $kvLocation"
}

Write-Host "Teardown abgeschlossen." -ForegroundColor Green
Write-Host "Status im Portal: Subscriptions > Resource Groups > $resourceGroupName"
