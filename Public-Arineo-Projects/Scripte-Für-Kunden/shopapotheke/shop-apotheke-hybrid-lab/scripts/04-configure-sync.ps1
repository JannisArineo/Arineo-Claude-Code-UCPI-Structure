#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)] [string] $EntraTenantId,
    [Parameter(Mandatory)] [string] $DomainName,
    [Parameter(Mandatory)] [PSCredential] $EntraCredential
)

Import-Module ADSync -ErrorAction Stop

Write-Host "Starte Full Sync..."
Start-ADSyncSyncCycle -PolicyType Initial

Write-Host "Warte auf Abschluss des Sync-Zyklus..."
do {
    Start-Sleep -Seconds 15
    $status = Get-ADSyncConnectorRunStatus
    Write-Host "Status: $($status.RunState)"
} while ($status.RunState -ne 'Idle')

Write-Host "Full Sync abgeschlossen."
