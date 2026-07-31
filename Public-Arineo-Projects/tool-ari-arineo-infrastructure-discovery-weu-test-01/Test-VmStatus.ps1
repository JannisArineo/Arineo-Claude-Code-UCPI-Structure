# Diagnose: Shows what Get-AzVM -Status actually returns for Statuses
param([string]$TenantId = 'd01b3123-27c3-495d-960e-b204689ebb48')

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off

Connect-AzAccount -TenantId $TenantId | Out-Null
Write-Host "[OK] Connected" -ForegroundColor Green

Write-Host "`n--- Test 1: Get-AzVM -Status (without -Name) ---" -ForegroundColor Cyan
$vms = Get-AzVM -Status
$first = $vms | Select-Object -First 1
Write-Host "VM: $($first.Name)  |  Statuses count: $($first.Statuses.Count)"
$first.Statuses | Format-Table Code, DisplayStatus -AutoSize

Write-Host "`n--- Test 2: Get-AzVM -ResourceGroupName X -Status ---" -ForegroundColor Cyan
$vms2 = Get-AzVM -ResourceGroupName $first.ResourceGroupName -Status
$first2 = $vms2 | Where-Object { $_.Name -eq $first.Name }
Write-Host "VM: $($first2.Name)  |  Statuses count: $($first2.Statuses.Count)"
$first2.Statuses | Format-Table Code, DisplayStatus -AutoSize

Write-Host "`n--- Test 3: Get-AzVM -ResourceGroupName X -Name Y -Status ---" -ForegroundColor Cyan
$vm3 = Get-AzVM -ResourceGroupName $first.ResourceGroupName -Name $first.Name -Status
Write-Host "VM: $($vm3.Name)  |  Statuses count: $($vm3.Statuses.Count)"
$vm3.Statuses | Format-Table Code, DisplayStatus -AutoSize
