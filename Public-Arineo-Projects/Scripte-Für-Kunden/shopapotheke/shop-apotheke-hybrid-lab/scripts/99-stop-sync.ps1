#Requires -RunAsAdministrator

Import-Module ADSync -ErrorAction Stop

Write-Host "Stoppe Entra Connect Sync-Scheduler..."
Set-ADSyncScheduler -SyncCycleEnabled $false

Write-Host "Warte auf laufende Sync-Jobs..."
do {
    Start-Sleep -Seconds 10
    $status = Get-ADSyncConnectorRunStatus
} while ($status.RunState -ne 'Idle')

Write-Host "Sync gestoppt. Teardown kann jetzt sicher durchgefuehrt werden."
