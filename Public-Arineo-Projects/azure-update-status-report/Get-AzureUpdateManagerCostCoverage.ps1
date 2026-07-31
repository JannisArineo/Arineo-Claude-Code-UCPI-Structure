#requires -Version 5.1

[CmdletBinding()]
param(
    [Parameter()]
    [string[]] $SubscriptionId,

    [Parameter()]
    [string[]] $ResourceGroupName,

    [Parameter()]
    [string[]] $MachineName,

    [Parameter()]
    [ValidateSet('CurrentContext', 'Interactive', 'ManagedIdentity')]
    [string] $Authentication = 'CurrentContext',

    [Parameter()]
    [string] $TenantId,

    [Parameter()]
    [string] $ManagedIdentityAccountId,

    [Parameter()]
    [ValidateSet('Table', 'Object', 'Csv', 'Json', 'Html')]
    [string] $OutputFormat = 'Table',

    [Parameter()]
    [string] $OutputPath,

    [Parameter()]
    [ValidateRange(0, 1000)]
    [decimal] $ArcMonthlyListPriceUsd = 5
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-RequiredModule {
    param([Parameter(Mandatory)][string] $Name)

    if (-not (Get-Module -ListAvailable -Name $Name)) {
        throw "Das erforderliche PowerShell-Modul '$Name' ist nicht installiert. Installation: Install-Module $Name -Scope CurrentUser"
    }

    Import-Module $Name -ErrorAction Stop
}

function Connect-CostCoverageAzureAccount {
    param(
        [Parameter(Mandatory)][string] $Method,
        [Parameter()][string] $Tenant,
        [Parameter()][string] $IdentityAccountId
    )

    switch ($Method) {
        'CurrentContext' {
            $context = Get-AzContext -ErrorAction SilentlyContinue
            if (-not $context -or -not $context.Account) {
                throw "Es ist kein Azure-Kontext vorhanden. Zuerst 'Connect-AzAccount' ausführen oder -Authentication Interactive beziehungsweise ManagedIdentity verwenden."
            }
        }
        'Interactive' {
            $parameters = @{}
            if ($Tenant) {
                $parameters.Tenant = $Tenant
            }
            $null = Connect-AzAccount @parameters
        }
        'ManagedIdentity' {
            $parameters = @{ Identity = $true }
            if ($IdentityAccountId) {
                $parameters.AccountId = $IdentityAccountId
            }
            $null = Connect-AzAccount @parameters
        }
    }
}

function Invoke-PagedResourceGraphQuery {
    param(
        [Parameter(Mandatory)][string] $Query,
        [Parameter(Mandatory)][string[]] $Subscriptions
    )

    $results = [System.Collections.Generic.List[object]]::new()
    $skipToken = $null

    do {
        $parameters = @{
            Query        = $Query
            Subscription = $Subscriptions
            First        = 1000
        }
        if ($skipToken) {
            $parameters.SkipToken = $skipToken
        }

        $response = Search-AzGraph @parameters
        foreach ($item in $response.Data) {
            $results.Add($item)
        }
        $skipToken = $response.SkipToken
    } while ($skipToken)

    return $results.ToArray()
}

function Invoke-OptionalAzRestGet {
    param([Parameter(Mandatory)][string] $Path)

    try {
        $response = Invoke-AzRestMethod -Method GET -Path $Path
        $value = $null
        if ($response.StatusCode -eq 200 -and $response.Content) {
            $value = $response.Content | ConvertFrom-Json
        }

        return [pscustomobject]@{
            Succeeded  = ($response.StatusCode -in @(200, 404))
            Found      = ($response.StatusCode -eq 200)
            Value      = $value
            StatusCode = $response.StatusCode
        }
    }
    catch {
        $statusCode = $null
        $responseProperty = $_.Exception.PSObject.Properties['Response']
        if ($responseProperty -and $responseProperty.Value) {
            $statusCodeProperty = $responseProperty.Value.PSObject.Properties['StatusCode']
            if ($statusCodeProperty) {
                $statusCode = [int] $statusCodeProperty.Value
            }
        }

        return [pscustomobject]@{
            Succeeded  = ($statusCode -eq 404)
            Found      = $false
            Value      = $null
            StatusCode = $statusCode
        }
    }
}

function Get-ObjectPropertyValue {
    param(
        [Parameter()][AllowNull()][object] $InputObject,
        [Parameter(Mandatory)][string] $Name
    )

    if ($null -eq $InputObject) {
        return $null
    }

    $property = $InputObject.PSObject.Properties[$Name]
    if ($property) {
        return $property.Value
    }

    return $null
}

function Resolve-OutputPath {
    param(
        [Parameter(Mandatory)][string] $Format,
        [Parameter()][string] $Path
    )

    if ($Path) {
        return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    }

    $fileName = 'AzureUpdateManagerCostCoverage-{0}.{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $Format.ToLowerInvariant()
    return Join-Path -Path (Get-Location) -ChildPath $fileName
}

function Initialize-OutputDirectory {
    param([Parameter(Mandatory)][string] $Path)

    $parentDirectory = Split-Path -Path $Path -Parent
    if ($parentDirectory -and -not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        $null = New-Item -Path $parentDirectory -ItemType Directory -Force
    }
}

function ConvertTo-CostCoverageHtml {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Items
    )

    $coveredCount = @($Items | Where-Object CostCoverage -eq 'Covered').Count
    $likelyCoveredCount = @($Items | Where-Object CostCoverage -eq 'LikelyCovered').Count
    $chargeableCount = @($Items | Where-Object CostCoverage -eq 'PotentiallyChargeable').Count
    $unknownCount = @($Items | Where-Object CostCoverage -eq 'Unknown').Count
    $estimatedCost = ($Items | Measure-Object EstimatedMonthlyCostUsd -Sum).Sum
    if ($null -eq $estimatedCost) {
        $estimatedCost = 0
    }

    $head = @"
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
    body { font-family: Arial, sans-serif; margin: 2rem; color: #1f2937; background: #f8fafc; }
    .notice { padding: 1rem; border-left: .3rem solid #b45309; background: #fffbeb; }
    .summary { display: flex; flex-wrap: wrap; gap: .75rem; margin: 1.5rem 0; }
    .card { min-width: 10rem; padding: 1rem; border-radius: .5rem; background: white; box-shadow: 0 1px 3px rgba(0, 0, 0, .12); }
    .card strong { display: block; margin-top: .35rem; font-size: 1.4rem; }
    table { width: 100%; border-collapse: collapse; background: white; font-size: .9rem; }
    th, td { padding: .6rem; border: 1px solid #e2e8f0; text-align: left; vertical-align: top; }
    th { background: #e2e8f0; }
    tr:nth-child(even) { background: #f8fafc; }
    .covered { color: #15803d; font-weight: 700; }
    .potential { color: #b91c1c; font-weight: 700; }
    .unknown { color: #b45309; font-weight: 700; }
</style>
"@

    $summary = @"
<h1>Azure Update Manager – Kostenabdeckung</h1>
<p>Erstellt am $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss K')</p>
<div class="notice">Technische Schätzung auf Basis sichtbarer Azure-Konfigurationen. Keine Rechnung oder verbindliche Lizenzfeststellung. Individuelle Verträge, Rabatte, Azure Local und Security-Connector-Sonderfälle müssen separat geprüft werden.</div>
<div class="summary">
    <div class="card">Abgedeckt<strong>$coveredCount</strong></div>
    <div class="card">Voraussichtlich abgedeckt<strong>$likelyCoveredCount</strong></div>
    <div class="card">Potenziell kostenpflichtig<strong>$chargeableCount</strong></div>
    <div class="card">Unklar<strong>$unknownCount</strong></div>
    <div class="card">Max. Listenpreis/Monat<strong>$estimatedCost USD</strong></div>
</div>
"@

    $html = $Items |
        ConvertTo-Html -Head $head -PreContent $summary -Title 'Azure Update Manager – Kostenabdeckung'
    $html = $html -replace '<td>Covered</td>', '<td class="covered">Covered</td>'
    $html = $html -replace '<td>LikelyCovered</td>', '<td class="covered">LikelyCovered</td>'
    $html = $html -replace '<td>PotentiallyChargeable</td>', '<td class="potential">PotentiallyChargeable</td>'
    $html = $html -replace '<td>Unknown</td>', '<td class="unknown">Unknown</td>'
    return $html
}

Assert-RequiredModule -Name 'Az.Accounts'
Assert-RequiredModule -Name 'Az.ResourceGraph'
if (-not (Get-Command -Name 'Invoke-AzRestMethod' -ErrorAction SilentlyContinue)) {
    throw "Das Cmdlet 'Invoke-AzRestMethod' fehlt. Bitte das Modul Az.Accounts aktualisieren: Update-Module Az.Accounts"
}
Connect-CostCoverageAzureAccount -Method $Authentication -Tenant $TenantId -IdentityAccountId $ManagedIdentityAccountId

if (-not $SubscriptionId) {
    $SubscriptionId = @(
        Get-AzSubscription |
            Where-Object State -eq 'Enabled' |
            Select-Object -ExpandProperty Id
    )
}

if (-not $SubscriptionId) {
    throw 'Für das angemeldete Konto wurden keine aktivierten Azure-Abonnements gefunden.'
}

$machineQuery = @"
Resources
| where type in~ ("microsoft.compute/virtualmachines", "microsoft.hybridcompute/machines")
| extend machineType = iff(type =~ "microsoft.hybridcompute/machines", "Azure Arc", "Azure VM")
| project id, machineName = name, machineType, resourceGroup, subscriptionId, location,
          arcStatus = iff(machineType == "Azure Arc", tostring(properties.status), "n/a"),
          osName = iff(machineType == "Azure Arc", tostring(properties.osName), tostring(properties.storageProfile.osDisk.osType))
| order by id asc
"@

$machines = @(Invoke-PagedResourceGraphQuery -Query $machineQuery -Subscriptions $SubscriptionId)
if ($ResourceGroupName) {
    $machines = @($machines | Where-Object { $_.resourceGroup -in $ResourceGroupName })
}
if ($MachineName) {
    $machines = @($machines | Where-Object { $_.machineName -in $MachineName })
}

$results = foreach ($machine in $machines) {
    if ($machine.machineType -eq 'Azure VM') {
        [pscustomobject]@{
            MachineName             = $machine.machineName
            MachineType             = $machine.machineType
            ResourceGroup           = $machine.resourceGroup
            SubscriptionId          = $machine.subscriptionId
            ArcStatus               = $machine.arcStatus
            OsName                  = $machine.osName
            DefenderPlan            = 'n/a'
            EsuEnabled              = 'n/a'
            SoftwareAssurance       = 'n/a'
            WindowsServerPayGo      = 'n/a'
            CostCoverage            = 'Covered'
            CoverageReason          = 'Azure VM: Azure Update Manager ohne Zusatzkosten'
            EstimatedMonthlyCostUsd = [decimal] 0
            CheckStatus             = 'Complete'
        }
        continue
    }

    $pricingPath = '{0}/providers/Microsoft.Security/pricings/VirtualMachines?api-version=2024-01-01' -f $machine.id
    $licensePath = '{0}/licenseProfiles/default?api-version=2025-01-13' -f $machine.id
    $pricingResult = Invoke-OptionalAzRestGet -Path $pricingPath
    $licenseResult = Invoke-OptionalAzRestGet -Path $licensePath

    $defenderPlan = 'Unknown'
    $defenderP2 = $false
    if ($pricingResult.Found) {
        $pricingProperties = Get-ObjectPropertyValue -InputObject $pricingResult.Value -Name 'properties'
        $pricingTier = Get-ObjectPropertyValue -InputObject $pricingProperties -Name 'pricingTier'
        $pricingSubPlan = Get-ObjectPropertyValue -InputObject $pricingProperties -Name 'subPlan'
        $defenderPlan = '{0}/{1}' -f $pricingTier, $pricingSubPlan
        $defenderP2 = (
            $pricingTier -eq 'Standard' -and
            $pricingSubPlan -eq 'P2'
        )
    }

    $esuEnabled = $false
    $softwareAssurance = $false
    $windowsServerPayGo = $false
    if ($licenseResult.Found) {
        $licenseProperties = Get-ObjectPropertyValue -InputObject $licenseResult.Value -Name 'properties'
        $esuProfile = Get-ObjectPropertyValue -InputObject $licenseProperties -Name 'esuProfile'
        $assignedLicense = Get-ObjectPropertyValue -InputObject $esuProfile -Name 'assignedLicense'
        $esuKeyState = Get-ObjectPropertyValue -InputObject $esuProfile -Name 'esuKeyState'
        $softwareAssuranceProfile = Get-ObjectPropertyValue -InputObject $licenseProperties -Name 'softwareAssurance'
        $softwareAssuranceCustomer = Get-ObjectPropertyValue -InputObject $softwareAssuranceProfile -Name 'softwareAssuranceCustomer'
        $productProfile = Get-ObjectPropertyValue -InputObject $licenseProperties -Name 'productProfile'
        $productType = Get-ObjectPropertyValue -InputObject $productProfile -Name 'productType'
        $subscriptionStatus = Get-ObjectPropertyValue -InputObject $productProfile -Name 'subscriptionStatus'
        $esuEnabled = (
            -not [string]::IsNullOrWhiteSpace([string] $assignedLicense) -and
            $esuKeyState -eq 'Active'
        )
        $softwareAssurance = ($softwareAssuranceCustomer -eq $true)
        $windowsServerPayGo = (
            $productType -eq 'WindowsServer' -and
            $subscriptionStatus -eq 'Enabled'
        )
    }

    $checkComplete = ($pricingResult.Found -and $licenseResult.Succeeded)
    if ($esuEnabled) {
        $coverage = 'Covered'
        $reason = 'Aktive, über Azure Arc zugewiesene ESU-Lizenz erkannt'
        $estimatedCost = [decimal] 0
    }
    elseif ($softwareAssurance) {
        $coverage = 'LikelyCovered'
        $reason = 'Software-Assurance-Kennzeichen im Arc-Lizenzprofil erkannt'
        $estimatedCost = [decimal] 0
    }
    elseif ($windowsServerPayGo) {
        $coverage = 'LikelyCovered'
        $reason = 'Windows Server Pay-as-you-go ist im Arc-Lizenzprofil aktiviert'
        $estimatedCost = [decimal] 0
    }
    elseif ($defenderP2) {
        $coverage = 'LikelyCovered'
        $reason = 'Defender for Servers P2 erkannt; Security-Connector-Sonderfälle separat prüfen'
        $estimatedCost = [decimal] 0
    }
    elseif (-not $checkComplete) {
        $coverage = 'Unknown'
        $reason = 'Mindestens eine Konfigurationsabfrage war nicht möglich; Berechtigungen und Provider prüfen'
        $estimatedCost = $null
    }
    else {
        $coverage = 'PotentiallyChargeable'
        $reason = 'Keine technisch erkennbare Kostenabdeckung gefunden'
        $estimatedCost = $ArcMonthlyListPriceUsd
    }

    [pscustomobject]@{
        MachineName             = $machine.machineName
        MachineType             = $machine.machineType
        ResourceGroup           = $machine.resourceGroup
        SubscriptionId          = $machine.subscriptionId
        ArcStatus               = $machine.arcStatus
        OsName                  = $machine.osName
        DefenderPlan            = $defenderPlan
        EsuEnabled              = $esuEnabled
        SoftwareAssurance       = $softwareAssurance
        WindowsServerPayGo      = $windowsServerPayGo
        CostCoverage            = $coverage
        CoverageReason          = $reason
        EstimatedMonthlyCostUsd = $estimatedCost
        CheckStatus             = $(if ($checkComplete) { 'Complete' } else { 'Partial' })
    }
}

$results = @($results | Sort-Object SubscriptionId, ResourceGroup, MachineName)

switch ($OutputFormat) {
    'Object' {
        $results
    }
    'Table' {
        $results |
            Select-Object MachineName, MachineType, DefenderPlan, EsuEnabled, SoftwareAssurance, WindowsServerPayGo, CostCoverage, EstimatedMonthlyCostUsd |
            Format-Table -AutoSize
    }
    'Csv' {
        $resolvedPath = Resolve-OutputPath -Format $OutputFormat -Path $OutputPath
        Initialize-OutputDirectory -Path $resolvedPath
        $results | Export-Csv -Path $resolvedPath -NoTypeInformation -Encoding UTF8
        Write-Information "CSV-Bericht gespeichert: $resolvedPath" -InformationAction Continue
    }
    'Json' {
        $resolvedPath = Resolve-OutputPath -Format $OutputFormat -Path $OutputPath
        Initialize-OutputDirectory -Path $resolvedPath
        $results | ConvertTo-Json -Depth 6 | Set-Content -Path $resolvedPath -Encoding UTF8
        Write-Information "JSON-Bericht gespeichert: $resolvedPath" -InformationAction Continue
    }
    'Html' {
        $resolvedPath = Resolve-OutputPath -Format $OutputFormat -Path $OutputPath
        Initialize-OutputDirectory -Path $resolvedPath
        ConvertTo-CostCoverageHtml -Items $results | Set-Content -Path $resolvedPath -Encoding UTF8
        Write-Information "HTML-Bericht gespeichert: $resolvedPath" -InformationAction Continue
    }
}
