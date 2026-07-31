#requires -Version 5.1

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$projectRoot = $PSScriptRoot
$scriptPath = Join-Path $projectRoot 'Get-AzureUpdateStatus.ps1'
$costScriptPath = Join-Path $projectRoot 'Get-AzureUpdateManagerCostCoverage.ps1'
$maintenanceScriptPath = Join-Path $projectRoot 'Invoke-AzureUpdateMaintenance.ps1'
$errors = $null
$tokens = $null

$null = [System.Management.Automation.Language.Parser]::ParseFile(
    $scriptPath,
    [ref] $tokens,
    [ref] $errors
)

if ($errors.Count -gt 0) {
    $messages = $errors | ForEach-Object { $_.Message }
    throw "PowerShell-Syntaxprüfung fehlgeschlagen:`n$($messages -join "`n")"
}

$costErrors = $null
$costTokens = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile(
    $costScriptPath,
    [ref] $costTokens,
    [ref] $costErrors
)

if ($costErrors.Count -gt 0) {
    $messages = $costErrors | ForEach-Object { $_.Message }
    throw "Syntaxprüfung des Kostenskripts fehlgeschlagen:`n$($messages -join "`n")"
}

$maintenanceErrors = $null
$maintenanceTokens = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile(
    $maintenanceScriptPath,
    [ref] $maintenanceTokens,
    [ref] $maintenanceErrors
)
if ($maintenanceErrors.Count -gt 0) {
    $messages = $maintenanceErrors | ForEach-Object { $_.Message }
    throw "Syntaxprüfung des Maintenance-Skripts fehlgeschlagen:`n$($messages -join "`n")"
}

$requiredContent = @(
    'microsoft.compute/virtualmachines',
    'microsoft.hybridcompute/machines',
    'patchassessmentresources',
    'Search-AzGraph',
    'ConvertTo-UpdateStatusHtml'
)

$scriptContent = Get-Content -Path $scriptPath -Raw
foreach ($expectedText in $requiredContent) {
    if ($scriptContent -notmatch [regex]::Escape($expectedText)) {
        throw "Erwarteter Skriptbestandteil fehlt: $expectedText"
    }
}

if ($scriptContent -match '(?m)^let\s+latestAssessments\s*=') {
    throw "Nicht unterstütztes Resource-Graph-let-Statement gefunden. Die Bewertungsdaten müssen als inline Join abgefragt werden."
}

$costScriptContent = Get-Content -Path $costScriptPath -Raw
foreach ($expectedText in @('Microsoft.Security/pricings/VirtualMachines', 'licenseProfiles/default', 'PotentiallyChargeable')) {
    if ($costScriptContent -notmatch [regex]::Escape($expectedText)) {
        throw "Erwarteter Bestandteil im Kostenskript fehlt: $expectedText"
    }
}

$maintenanceContent = Get-Content -Path $maintenanceScriptPath -Raw
foreach ($expectedText in @("rebootSetting = 'Never'", 'ShouldContinue', '/installPatches', '/restart')) {
    if ($maintenanceContent -notmatch [regex]::Escape($expectedText)) {
        throw "Erwarteter Sicherheitsbestandteil im Maintenance-Skript fehlt: $expectedText"
    }
}

Write-Output 'Projektprüfung erfolgreich.'
