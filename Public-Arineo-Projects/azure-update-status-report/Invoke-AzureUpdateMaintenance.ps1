#requires -Version 5.1

[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter()]
    [ValidateSet('Report', 'Install', 'Restart')]
    [string] $Mode = 'Report',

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
    [ValidateSet('Critical', 'Security', 'UpdateRollUp', 'FeaturePack', 'ServicePack', 'Definition', 'Tools', 'Updates')]
    [string[]] $WindowsClassification = @('Critical', 'Security'),

    [Parameter()]
    [ValidateSet('Critical', 'Security', 'Other')]
    [string[]] $LinuxClassification = @('Critical', 'Security'),

    [Parameter()]
    [switch] $ExcludeWindowsUpdatesRequiringReboot,

    [Parameter()]
    [ValidatePattern('^PT(?=\d|.*[HM])(?:(?:\d+)H)?(?:(?:\d+)M)?$')]
    [string] $MaximumDuration = 'PT4H',

    [Parameter()]
    [ValidateSet('Table', 'Object', 'Csv', 'Json', 'Html')]
    [string] $OutputFormat = 'Table',

    [Parameter()]
    [string] $OutputPath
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

function Connect-MaintenanceAzureAccount {
    param(
        [Parameter(Mandatory)][string] $Method,
        [Parameter()][string] $Tenant,
        [Parameter()][string] $IdentityAccountId
    )

    switch ($Method) {
        'CurrentContext' {
            $context = Get-AzContext -ErrorAction SilentlyContinue
            if (-not $context -or -not $context.Account) {
                throw "Es ist kein Azure-Kontext vorhanden. Zuerst 'Connect-AzAccount' ausführen oder eine andere Authentifizierung wählen."
            }
        }
        'Interactive' {
            $parameters = @{}
            if ($Tenant) { $parameters.Tenant = $Tenant }
            $null = Connect-AzAccount @parameters
        }
        'ManagedIdentity' {
            $parameters = @{ Identity = $true }
            if ($IdentityAccountId) { $parameters.AccountId = $IdentityAccountId }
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
        $parameters = @{ Query = $Query; Subscription = $Subscriptions; First = 1000 }
        if ($skipToken) { $parameters.SkipToken = $skipToken }
        $response = Search-AzGraph @parameters
        foreach ($item in $response.Data) { $results.Add($item) }
        $skipToken = $response.SkipToken
    } while ($skipToken)
    return $results.ToArray()
}

function Resolve-OutputPath {
    param(
        [Parameter(Mandatory)][string] $Format,
        [Parameter()][string] $Path,
        [Parameter(Mandatory)][string] $ReportMode
    )

    if ($Path) {
        return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    }
    $fileName = 'AzureUpdateMaintenance-{0}-{1}.{2}' -f $ReportMode, (Get-Date -Format 'yyyyMMdd-HHmmss'), $Format.ToLowerInvariant()
    return Join-Path -Path (Get-Location) -ChildPath $fileName
}

function Initialize-OutputDirectory {
    param([Parameter(Mandatory)][string] $Path)

    $parentDirectory = Split-Path -Path $Path -Parent
    if ($parentDirectory -and -not (Test-Path -LiteralPath $parentDirectory -PathType Container)) {
        $null = New-Item -Path $parentDirectory -ItemType Directory -Force
    }
}

function ConvertTo-MaintenanceHtml {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]] $Items,
        [Parameter(Mandatory)][string] $ReportMode
    )

    $head = @"
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
body { font-family: Arial, sans-serif; margin: 2rem; color: #1f2937; background: #f8fafc; }
.notice { padding: 1rem; border-left: .3rem solid #b45309; background: #fffbeb; margin-bottom: 1rem; }
table { width: 100%; border-collapse: collapse; background: white; font-size: .9rem; }
th, td { padding: .6rem; border: 1px solid #e2e8f0; text-align: left; vertical-align: top; }
th { background: #e2e8f0; }
tr:nth-child(even) { background: #f8fafc; }
</style>
"@
    $preContent = @"
<h1>Azure Update Maintenance – $ReportMode</h1>
<p>Erstellt am $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss K')</p>
<div class="notice">Patchinstallationen verwenden immer RebootSetting=Never. Ein Neustart ist ausschließlich über den separaten Modus Restart und nach interaktiver Bestätigung möglich.</div>
"@
    return $Items | ConvertTo-Html -Head $head -PreContent $preContent -Title "Azure Update Maintenance – $ReportMode"
}

function Write-MaintenanceOutput {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]] $Items,
        [Parameter(Mandatory)][string] $Format,
        [Parameter()][string] $Path,
        [Parameter(Mandatory)][string] $ReportMode
    )

    if ($Format -eq 'Object') { return $Items }
    if ($Format -eq 'Table') { return $Items | Format-Table -AutoSize }

    $resolvedPath = Resolve-OutputPath -Format $Format -Path $Path -ReportMode $ReportMode
    Initialize-OutputDirectory -Path $resolvedPath
    switch ($Format) {
        'Csv' { $Items | Export-Csv -Path $resolvedPath -NoTypeInformation -Encoding UTF8 }
        'Json' { $Items | ConvertTo-Json -Depth 8 | Set-Content -Path $resolvedPath -Encoding UTF8 }
        'Html' { ConvertTo-MaintenanceHtml -Items $Items -ReportMode $ReportMode | Set-Content -Path $resolvedPath -Encoding UTF8 }
    }
    Write-Information "Bericht gespeichert: $resolvedPath" -InformationAction Continue
}

function Invoke-PatchInstallation {
    param(
        [Parameter(Mandatory)][object] $Machine,
        [Parameter(Mandatory)][string[]] $WindowsClassifications,
        [Parameter(Mandatory)][string[]] $LinuxClassifications,
        [Parameter(Mandatory)][bool] $ExcludeRebootUpdates,
        [Parameter(Mandatory)][string] $Duration
    )

    if ($Machine.machineType -eq 'Azure Arc' -and $Machine.connectionStatus -ne 'Connected') {
        return [pscustomobject]@{
            MachineName = $Machine.machineName; MachineType = $Machine.machineType; Action = 'Install'
            Status = 'Skipped'; RebootSetting = 'Never'; Details = "Arc-Server ist nicht verbunden: $($Machine.connectionStatus)"
        }
    }

    $body = @{ maximumDuration = $Duration; rebootSetting = 'Never' }
    if ($Machine.osType -match '(?i)linux') {
        $body.linuxParameters = @{ classificationsToInclude = $LinuxClassifications }
    }
    elseif ($Machine.osType -match '(?i)windows') {
        $body.windowsParameters = @{
            classificationsToInclude  = $WindowsClassifications
            excludeKbsRequiringReboot = $ExcludeRebootUpdates
        }
    }
    else {
        return [pscustomobject]@{
            MachineName = $Machine.machineName; MachineType = $Machine.machineType; Action = 'Install'
            Status = 'Skipped'; RebootSetting = 'Never'; Details = "Betriebssystem nicht eindeutig erkannt: $($Machine.osType)"
        }
    }

    $apiVersion = if ($Machine.machineType -eq 'Azure Arc') { '2025-01-13' } else { '2025-04-01' }
    $path = '{0}/installPatches?api-version={1}' -f $Machine.id, $apiVersion
    try {
        $response = Invoke-AzRestMethod -Method POST -Path $path -Payload ($body | ConvertTo-Json -Depth 6 -Compress)
        $details = if ($response.Content) { $response.Content } else { 'Operation wurde von Azure angenommen.' }
        return [pscustomobject]@{
            MachineName = $Machine.machineName; MachineType = $Machine.machineType; Action = 'Install'
            Status = "HTTP $($response.StatusCode)"; RebootSetting = 'Never'; Details = $details
        }
    }
    catch {
        return [pscustomobject]@{
            MachineName = $Machine.machineName; MachineType = $Machine.machineType; Action = 'Install'
            Status = 'Failed'; RebootSetting = 'Never'; Details = $_.Exception.Message
        }
    }
}

Assert-RequiredModule -Name 'Az.Accounts'
Assert-RequiredModule -Name 'Az.ResourceGraph'
if (-not (Get-Command -Name 'Invoke-AzRestMethod' -ErrorAction SilentlyContinue)) {
    throw "Das Cmdlet 'Invoke-AzRestMethod' fehlt. Bitte Az.Accounts aktualisieren: Update-Module Az.Accounts"
}
Connect-MaintenanceAzureAccount -Method $Authentication -Tenant $TenantId -IdentityAccountId $ManagedIdentityAccountId

if (-not $SubscriptionId) {
    $SubscriptionId = @(Get-AzSubscription | Where-Object State -eq 'Enabled' | Select-Object -ExpandProperty Id)
}
if (-not $SubscriptionId) { throw 'Keine aktivierten Azure-Abonnements gefunden.' }

if ($Mode -ne 'Report') {
    if (@($SubscriptionId).Count -ne 1 -or @($ResourceGroupName).Count -ne 1 -or -not $MachineName) {
        throw 'Für Install und Restart müssen genau eine SubscriptionId, genau eine ResourceGroupName und mindestens ein MachineName explizit angegeben werden.'
    }
}

$machineQuery = @"
Resources
| where type in~ ("microsoft.compute/virtualmachines", "microsoft.hybridcompute/machines")
| extend machineType = iff(type =~ "microsoft.hybridcompute/machines", "Azure Arc", "Azure VM")
| extend osType = iff(machineType == "Azure Arc", tostring(properties.osType), tostring(properties.storageProfile.osDisk.osType))
| project id, machineName = name, machineType, resourceGroup, subscriptionId, location, osType,
          connectionStatus = iff(machineType == "Azure Arc", tostring(properties.status), "n/a")
| order by id asc
"@
$machines = @(Invoke-PagedResourceGraphQuery -Query $machineQuery -Subscriptions $SubscriptionId)
if ($ResourceGroupName) { $machines = @($machines | Where-Object { $_.resourceGroup -in $ResourceGroupName }) }
if ($MachineName) { $machines = @($machines | Where-Object { $_.machineName -in $MachineName }) }

if ($Mode -ne 'Report') {
    $missingMachines = @($MachineName | Where-Object { $_ -notin $machines.machineName })
    if ($missingMachines.Count -gt 0) {
        throw "Nicht gefundene Zielmaschinen: $($missingMachines -join ', ')"
    }
}

if ($Mode -eq 'Report') {
    $patchQuery = @"
patchassessmentresources
| where type has "softwarepatches"
| extend machineId = tostring(split(tolower(id), "/patchassessmentresults/")[0]), patch = parse_json(properties)
| project id, machineId, patchName = tostring(patch.patchName), kbId = tostring(patch.kbId),
          version = tostring(patch.version), classifications = tostring(patch.classifications),
          rebootRequired = tobool(patch.rebootRequired), publishedDateTime = todatetime(patch.publishedDateTime),
          lastModifiedDateTime = todatetime(patch.lastModifiedDateTime)
| order by id asc
"@
    $patches = @(Invoke-PagedResourceGraphQuery -Query $patchQuery -Subscriptions $SubscriptionId)
    $machineIndex = @{}
    foreach ($machine in $machines) { $machineIndex[$machine.id.ToLowerInvariant()] = $machine }
    $results = foreach ($patch in $patches) {
        if ($machineIndex.ContainsKey($patch.machineId)) {
            $machine = $machineIndex[$patch.machineId]
            [pscustomobject]@{
                MachineName = $machine.machineName; MachineType = $machine.machineType; ResourceGroup = $machine.resourceGroup
                OsType = $machine.osType; PatchName = $patch.patchName; KbId = $patch.kbId; Version = $patch.version
                Classifications = $patch.classifications; RebootRequired = $patch.rebootRequired
                PublishedDateTime = $patch.publishedDateTime; AssessmentTime = $patch.lastModifiedDateTime
            }
        }
    }
}
elseif ($Mode -eq 'Install') {
    $results = foreach ($machine in $machines) {
        $caption = "$($machine.machineType) $($machine.machineName): ausgewählte Klassifikationen installieren, kein Azure-Neustart"
        if ($PSCmdlet.ShouldProcess($caption, 'Patchinstallation starten') -and
            $PSCmdlet.ShouldContinue("Updates auf '$($machine.machineName)' installieren? Azure darf die Maschine dabei nicht neu starten.", 'Patchinstallation bestätigen')) {
            Invoke-PatchInstallation -Machine $machine -WindowsClassifications $WindowsClassification -LinuxClassifications $LinuxClassification -ExcludeRebootUpdates $ExcludeWindowsUpdatesRequiringReboot.IsPresent -Duration $MaximumDuration
        }
    }
}
else {
    $results = foreach ($machine in $machines) {
        if ($machine.machineType -eq 'Azure Arc') {
            [pscustomobject]@{
                MachineName = $machine.machineName; MachineType = $machine.machineType; Action = 'Restart'
                Status = 'ManualRequired'; Details = 'Klassische Arc-enabled Server besitzen keine direkte stabile Restart-API. Kein Neustart ausgelöst.'
            }
            continue
        }

        $caption = "Azure VM $($machine.machineName) neu starten"
        if ($PSCmdlet.ShouldProcess($caption, 'Neustart auslösen') -and
            $PSCmdlet.ShouldContinue("ACHTUNG: Soll '$($machine.machineName)' jetzt wirklich neu gestartet werden?", 'Neustart ausdrücklich bestätigen')) {
            try {
                $restartPath = '{0}/restart?api-version=2025-04-01' -f $machine.id
                $response = Invoke-AzRestMethod -Method POST -Path $restartPath
                [pscustomobject]@{
                    MachineName = $machine.machineName; MachineType = $machine.machineType; Action = 'Restart'
                    Status = "HTTP $($response.StatusCode)"; Details = 'Neustart wurde von Azure angenommen.'
                }
            }
            catch {
                [pscustomobject]@{
                    MachineName = $machine.machineName; MachineType = $machine.machineType; Action = 'Restart'
                    Status = 'Failed'; Details = $_.Exception.Message
                }
            }
        }
    }
}

$results = @($results)
Write-MaintenanceOutput -Items $results -Format $OutputFormat -Path $OutputPath -ReportMode $Mode
