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
    [ValidateRange(1, 30)]
    [int] $AssessmentMaxAgeDays = 7,

    [Parameter()]
    [ValidateSet('Table', 'Object', 'Csv', 'Json', 'Html')]
    [string] $OutputFormat = 'Table',

    [Parameter()]
    [string] $OutputPath
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-RequiredModule {
    param(
        [Parameter(Mandatory)]
        [string] $Name
    )

    if (-not (Get-Module -ListAvailable -Name $Name)) {
        throw "Das erforderliche PowerShell-Modul '$Name' ist nicht installiert. Installation: Install-Module $Name -Scope CurrentUser"
    }

    Import-Module $Name -ErrorAction Stop
}

function Connect-UpdateStatusAzureAccount {
    param(
        [Parameter(Mandatory)]
        [string] $Method,

        [Parameter()]
        [string] $Tenant,

        [Parameter()]
        [string] $IdentityAccountId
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
        [Parameter(Mandatory)]
        [string] $Query,

        [Parameter(Mandatory)]
        [string[]] $Subscriptions
    )

    $batchSize = 1000
    $skipToken = $null
    $results = [System.Collections.Generic.List[object]]::new()

    do {
        $parameters = @{
            Query        = $Query
            Subscription = $Subscriptions
            First        = $batchSize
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

function Resolve-OutputPath {
    param(
        [Parameter(Mandatory)]
        [string] $Format,

        [Parameter()]
        [string] $Path
    )

    if ($Path) {
        return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    }

    $extension = $Format.ToLowerInvariant()
    $fileName = 'AzureUpdateStatus-{0}.{1}' -f (Get-Date -Format 'yyyyMMdd-HHmmss'), $extension
    return Join-Path -Path (Get-Location) -ChildPath $fileName
}

function Initialize-OutputDirectory {
    param(
        [Parameter(Mandatory)]
        [string] $Path
    )

    $parentDirectory = Split-Path -Path $Path -Parent
    if ($parentDirectory -and -not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        $null = New-Item -Path $parentDirectory -ItemType Directory -Force
    }
}

function ConvertTo-UpdateStatusHtml {
    param(
        [Parameter(Mandatory)]
        [AllowEmptyCollection()]
        [object[]] $Items
    )

    $itemCount = @($Items).Count
    $upToDateCount = @($Items | Where-Object updateState -eq 'UpToDate').Count
    $updatesAvailableCount = @($Items | Where-Object updateState -eq 'UpdatesAvailable').Count
    $staleCount = @($Items | Where-Object updateState -eq 'Stale').Count
    $noAssessmentCount = @($Items | Where-Object updateState -eq 'NoAssessment').Count
    $generatedAt = Get-Date -Format 'yyyy-MM-dd HH:mm:ss K'

    $head = @"
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
    body { font-family: Arial, sans-serif; margin: 2rem; color: #1f2937; background: #f8fafc; }
    h1 { margin-bottom: .25rem; }
    .generated { color: #64748b; margin-top: 0; }
    .summary { display: flex; flex-wrap: wrap; gap: .75rem; margin: 1.5rem 0; }
    .card { min-width: 9rem; padding: 1rem; border-radius: .5rem; background: white; box-shadow: 0 1px 3px rgba(0, 0, 0, .12); }
    .card strong { display: block; margin-top: .35rem; font-size: 1.5rem; }
    table { width: 100%; border-collapse: collapse; background: white; box-shadow: 0 1px 3px rgba(0, 0, 0, .12); }
    th, td { padding: .65rem; border: 1px solid #e2e8f0; text-align: left; vertical-align: top; }
    th { background: #e2e8f0; }
    tr:nth-child(even) { background: #f8fafc; }
    .status { font-weight: 700; }
    .up-to-date { color: #15803d; }
    .updates-available { color: #b91c1c; }
    .stale { color: #b45309; }
    .no-assessment { color: #475569; }
</style>
"@

    $summary = @"
<h1>Azure Update Status Report</h1>
<p class="generated">Erstellt am $generatedAt</p>
<div class="summary">
    <div class="card">Maschinen<strong>$itemCount</strong></div>
    <div class="card">Aktuell<strong>$upToDateCount</strong></div>
    <div class="card">Updates verfügbar<strong>$updatesAvailableCount</strong></div>
    <div class="card">Veraltet<strong>$staleCount</strong></div>
    <div class="card">Ohne Bewertung<strong>$noAssessmentCount</strong></div>
</div>
"@

    $html = $Items |
        Select-Object machineName, machineType, resourceGroup, subscriptionId, location, osType, arcAgentStatus, updateState, assessmentTime, totalAvailableUpdates, criticalCount, securityCount, otherCount, rebootPending, patchService, assessmentError |
        ConvertTo-Html -Head $head -PreContent $summary -Title 'Azure Update Status Report'

    $html = $html -replace '<td>UpToDate</td>', '<td class="status up-to-date">UpToDate</td>'
    $html = $html -replace '<td>UpdatesAvailable</td>', '<td class="status updates-available">UpdatesAvailable</td>'
    $html = $html -replace '<td>Stale</td>', '<td class="status stale">Stale</td>'
    $html = $html -replace '<td>NoAssessment</td>', '<td class="status no-assessment">NoAssessment</td>'

    return $html
}

Assert-RequiredModule -Name 'Az.Accounts'
Assert-RequiredModule -Name 'Az.ResourceGraph'
Connect-UpdateStatusAzureAccount -Method $Authentication -Tenant $TenantId -IdentityAccountId $ManagedIdentityAccountId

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

$query = @"
Resources
| where type in~ ("microsoft.compute/virtualmachines", "microsoft.hybridcompute/machines")
| extend machineId = tolower(id)
| extend machineType = iff(type =~ "microsoft.hybridcompute/machines", "Azure Arc", "Azure VM")
| extend arcAgentStatus = iff(type =~ "microsoft.hybridcompute/machines", tostring(properties.status), "n/a")
| join kind=leftouter (
    patchassessmentresources
    | where type !has "softwarepatches"
    | extend machineId = tostring(split(tolower(id), "/patchassessmentresults/")[0])
    | extend assessmentTime = todatetime(properties.lastModifiedDateTime)
    | summarize arg_max(assessmentTime, properties) by machineId
    | extend assessment = parse_json(properties)
    | project machineId,
              assessmentTime,
              osType = tostring(assessment.osType),
              patchService = tostring(assessment.patchServiceUsed),
              rebootPending = tobool(assessment.rebootPending),
              criticalCount = toint(assessment.availablePatchCountByClassification.critical),
              securityCount = toint(assessment.availablePatchCountByClassification.security),
              updateRollupCount = toint(assessment.availablePatchCountByClassification.updateRollup),
              featurePackCount = toint(assessment.availablePatchCountByClassification.featurePack),
              servicePackCount = toint(assessment.availablePatchCountByClassification.servicePack),
              definitionCount = toint(assessment.availablePatchCountByClassification.definition),
              updatesCount = toint(assessment.availablePatchCountByClassification.updates),
              toolsCount = toint(assessment.availablePatchCountByClassification.tools),
              otherCount = toint(assessment.availablePatchCountByClassification.other),
              assessmentError = tostring(assessment.errorDetails)
) on machineId
| extend criticalCount = coalesce(criticalCount, toint(0)),
         securityCount = coalesce(securityCount, toint(0)),
         updateRollupCount = coalesce(updateRollupCount, toint(0)),
         featurePackCount = coalesce(featurePackCount, toint(0)),
         servicePackCount = coalesce(servicePackCount, toint(0)),
         definitionCount = coalesce(definitionCount, toint(0)),
         updatesCount = coalesce(updatesCount, toint(0)),
         toolsCount = coalesce(toolsCount, toint(0)),
         otherCount = coalesce(otherCount, toint(0))
| extend totalAvailableUpdates = criticalCount + securityCount + updateRollupCount + featurePackCount + servicePackCount + definitionCount + updatesCount + toolsCount + otherCount
| extend updateState = case(
    isnull(assessmentTime), "NoAssessment",
    assessmentTime < ago(${AssessmentMaxAgeDays}d), "Stale",
    totalAvailableUpdates == 0, "UpToDate",
    "UpdatesAvailable")
| project id,
          machineName = name,
          machineType,
          resourceGroup,
          subscriptionId,
          location,
          osType,
          arcAgentStatus,
          updateState,
          assessmentTime,
          totalAvailableUpdates,
          criticalCount,
          securityCount,
          otherCount,
          rebootPending,
          patchService,
          assessmentError
| order by id asc
"@

$results = @(Invoke-PagedResourceGraphQuery -Query $query -Subscriptions $SubscriptionId)

if ($ResourceGroupName) {
    $results = @($results | Where-Object { $_.resourceGroup -in $ResourceGroupName })
}

if ($MachineName) {
    $results = @($results | Where-Object { $_.machineName -in $MachineName })
}

$results = @($results | Sort-Object subscriptionId, resourceGroup, machineName)

switch ($OutputFormat) {
    'Object' {
        $results
    }
    'Table' {
        $results |
            Select-Object machineName, machineType, resourceGroup, osType, updateState, assessmentTime, totalAvailableUpdates, criticalCount, securityCount, rebootPending |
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
        $results | ConvertTo-Json -Depth 5 | Set-Content -Path $resolvedPath -Encoding UTF8
        Write-Information "JSON-Bericht gespeichert: $resolvedPath" -InformationAction Continue
    }
    'Html' {
        $resolvedPath = Resolve-OutputPath -Format $OutputFormat -Path $OutputPath
        Initialize-OutputDirectory -Path $resolvedPath
        ConvertTo-UpdateStatusHtml -Items $results | Set-Content -Path $resolvedPath -Encoding UTF8
        Write-Information "HTML-Bericht gespeichert: $resolvedPath" -InformationAction Continue
    }
}
