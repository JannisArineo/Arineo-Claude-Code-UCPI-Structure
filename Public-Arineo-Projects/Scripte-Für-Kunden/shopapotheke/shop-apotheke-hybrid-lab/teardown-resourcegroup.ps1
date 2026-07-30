#Requires -Version 7
<#
.SYNOPSIS
    Loescht die Azure-Ressourcen (VMs, Disks, NICs, RG) eines Labs.

.BESCHREIBUNG
    Laeuft NUR gegen Azure Resource Manager (ARM) - ruehrt Entra ID / Microsoft Graph
    ueberhaupt nicht an. Fuer synced User/Gruppen/CA-Policies siehe teardown-entra-users.ps1
    (ggf. in einem anderen Tenant auszufuehren, siehe dort).
#>
param(
    [Parameter(Mandatory)] [string] $CustomerName,
    [string] $SubscriptionId
)

if (-not $SubscriptionId) { $SubscriptionId = Read-Host "Subscription ID (die, in der die Lab-Ressourcen liegen)" }

az account set --subscription $SubscriptionId
if ($LASTEXITCODE -ne 0) {
    Write-Error "Konnte Subscription '$SubscriptionId' nicht setzen - az login pruefen."
    exit 1
}

# ── Resource Group Name aus Parameterdatei lesen (falls vorhanden) ────────────────────────
$paramFile = Get-ChildItem "$PSScriptRoot/bicep/parameters/generated/*.json" -ErrorAction SilentlyContinue |
    Where-Object {
        $p = Get-Content $_.FullName -Raw | ConvertFrom-Json
        $p.parameters.customerName.value -eq $CustomerName
    } | Select-Object -First 1

$resourceGroupName = "rg-hybrid-lab-$CustomerName"
if ($paramFile) {
    $paramValues = (Get-Content $paramFile.FullName -Raw | ConvertFrom-Json).parameters
    if ($paramValues.resourceGroupNameOverride.value) { $resourceGroupName = $paramValues.resourceGroupNameOverride.value }
    Write-Host "Resource Group (aus Parameterdatei): $resourceGroupName"
}
else {
    Write-Host "Keine Parameterdatei fuer customerName '$CustomerName' gefunden - nehme altes Namensschema an: $resourceGroupName" -ForegroundColor Yellow
}

Write-Host "=== Teardown Resource Group: $resourceGroupName ===" -ForegroundColor Red
$rg = az group show --name $resourceGroupName --output json 2>$null | ConvertFrom-Json
if (-not $rg) {
    Write-Host "Resource Group '$resourceGroupName' nicht gefunden. Nichts zu loeschen." -ForegroundColor Yellow
    exit 0
}

Write-Host ""
Write-Host "ACHTUNG: Folgendes wird unwiderruflich geloescht:" -ForegroundColor Red
Write-Host "  Resource Group: $resourceGroupName"
Write-Host "  Alle VMs, Disks, NICs darin (VNet/NSG nur, falls vom Lab selbst erstellt, nicht bei useExistingNetwork)"
Write-Host ""
$confirm = Read-Host "Bestaetigung: Gib den Kundennamen ein um fortzufahren [$CustomerName]"
if ($confirm -ne $CustomerName) {
    Write-Host "Abgebrochen." -ForegroundColor Yellow
    exit 0
}

Write-Host "Loesche Resource Group $resourceGroupName ..." -ForegroundColor Red
az group delete --name $resourceGroupName --yes --no-wait

Write-Host "Teardown abgeschlossen." -ForegroundColor Green
Write-Host "Status im Portal: Subscriptions > Resource Groups > $resourceGroupName"
