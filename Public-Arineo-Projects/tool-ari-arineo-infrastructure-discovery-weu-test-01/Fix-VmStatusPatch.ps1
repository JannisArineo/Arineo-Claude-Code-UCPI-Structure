# Patches Invoke-InfrastructureDiscovery.ps1 to query VM status per-VM with -Name
$scriptPath = Join-Path $PSScriptRoot "Invoke-InfrastructureDiscovery.ps1"
if (-not (Test-Path $scriptPath)) {
    $scriptPath = "C:\temp\Invoke-InfrastructureDiscovery.ps1"
}

$content  = Get-Content $scriptPath -Raw
$oldBlock = @'
    if ($RgFilter) {
        $allVms = $RgFilter | ForEach-Object { Get-AzVM -ResourceGroupName $_ -Status }
    } else {
        $allRgs = (Get-AzVM | Select-Object -ExpandProperty ResourceGroupName -Unique)
        $allVms = $allRgs | ForEach-Object { Get-AzVM -ResourceGroupName $_ -Status }
    }
'@
$newBlock = @'
    if ($RgFilter) {
        $vmList = $RgFilter | ForEach-Object { Get-AzVM -ResourceGroupName $_ }
    } else {
        $vmList = Get-AzVM
    }
    Write-Step "  Getting power state per VM (this takes ~1s per VM)..."
    $allVms = $vmList | ForEach-Object {
        Get-AzVM -ResourceGroupName $_.ResourceGroupName -Name $_.Name -Status
    }
'@

if ($content -notlike "*$($oldBlock.Trim())*") {
    Write-Host "[WARN] Pattern not found - script may already be patched or differs." -ForegroundColor Yellow
    Select-String $scriptPath -Pattern "allVms|vmList" | Select-Object LineNumber, Line
} else {
    ($content -replace [regex]::Escape($oldBlock), $newBlock) | Set-Content $scriptPath -Encoding UTF8
    Write-Host "[OK] Patch applied to: $scriptPath" -ForegroundColor Green
    Write-Host "     VMs will now be queried individually - status will show 'VM running' / 'VM deallocated'" -ForegroundColor Cyan
}
