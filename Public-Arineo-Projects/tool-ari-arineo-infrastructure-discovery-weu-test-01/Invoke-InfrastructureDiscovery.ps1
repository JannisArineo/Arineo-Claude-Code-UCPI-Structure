#Requires -Version 5.1
<#
.SYNOPSIS
    Read-only infrastructure discovery collector for Cardbox.
.DESCRIPTION
    Collects server, network, and Arc data from Azure and optionally runs
    read-only WinRM queries on discovered VMs. No changes are made.
.PARAMETER TenantId
    Azure AD Tenant ID. Required when MFA or Conditional Access forces re-authentication.
.PARAMETER SubscriptionId
    Azure Subscription ID to query. Defaults to current Az context.
.PARAMETER ResourceGroupFilter
    Limit collection to these Resource Group names (array).
.PARAMETER IncludeLocalQueries
    Run read-only WinRM queries on discovered Windows servers.
.PARAMETER OutputPath
    Directory for output files. Default: script directory.
.PARAMETER ExportCsv
    Also export CSV files alongside the JSON.
.EXAMPLE
    .\Invoke-InfrastructureDiscovery.ps1
.EXAMPLE
    .\Invoke-InfrastructureDiscovery.ps1 -ResourceGroupFilter 'rg-cardbox-prod' -IncludeLocalQueries -ExportCsv
#>
[CmdletBinding()]
param(
    [string]   $TenantId,
    [string]   $SubscriptionId,
    [string[]] $ResourceGroupFilter,
    [switch]   $IncludeLocalQueries,
    [string]   $OutputPath = $PSScriptRoot,
    [switch]   $ExportCsv
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Off  # disable any profile-inherited strict mode

# - Console helpers ------------------------------
function Write-Step { param($msg) Write-Host "  -> $msg" -ForegroundColor Cyan }
function Write-Ok   { param($msg) Write-Host "  [OK] $msg" -ForegroundColor Green }
function Write-Warn { param($msg) Write-Host "  [WARN] $msg" -ForegroundColor Yellow }
function New-Id     { param($prefix, $name) "$prefix-$($name -replace '[^a-zA-Z0-9\-]', '-')" }

# - Phase 1: Collect Azure VMs ------------------------
function Get-AzureVmInventory {
    param([string[]]$RgFilter)

    Write-Step 'Collecting Azure VMs...'

    $servers   = [System.Collections.Generic.List[object]]::new()
    $nics      = [System.Collections.Generic.List[object]]::new()
    $ips       = [System.Collections.Generic.List[object]]::new()
    $subnets   = [System.Collections.Generic.List[object]]::new()
    $relations = [System.Collections.Generic.List[object]]::new()
    $subnetCache = @{}

    $subscriptionName = (Get-AzContext).Subscription.Name
    $subscriptionId   = (Get-AzContext).Subscription.Id

    # -Status populates NetworkProfile; separate per-VM call gets accurate power state
    if ($RgFilter) {
        $allVms = $RgFilter | ForEach-Object { Get-AzVM -ResourceGroupName $_ -Status }
    } else {
        $allRgs = (Get-AzVM | Select-Object -ExpandProperty ResourceGroupName -Unique)
        $allVms = $allRgs | ForEach-Object { Get-AzVM -ResourceGroupName $_ -Status }
    }
    Write-Step "Getting power state for $($allVms.Count) VM(s) individually..."
    $statusMap = @{}
    $allVms | ForEach-Object {
        $sv = Get-AzVM -ResourceGroupName $_.ResourceGroupName -Name $_.Name -Status
        $ps = $sv.Statuses | Where-Object { $_.Code -like 'PowerState/*' } | Select-Object -First 1
        $statusMap[$_.Name] = if ($ps) { $ps.DisplayStatus } else { 'Unknown' }
    }

    foreach ($vm in $allVms) {
        $serverId   = New-Id 'srv' $vm.Name
        $powerState = if ($statusMap.ContainsKey($vm.Name)) { $statusMap[$vm.Name] } else { 'Unknown' }

        $hostname = $null
        if ($vm.OSProfile) { $hostname = $vm.OSProfile.ComputerName }
        $vmOs   = $null
        if ($vm.StorageProfile -and $vm.StorageProfile.OsDisk) { $vmOs = $vm.StorageProfile.OsDisk.OsType }
        $vmSize = $null
        if ($vm.HardwareProfile) { $vmSize = $vm.HardwareProfile.VmSize }

        $serverEntry = [ordered]@{
            id                    = $serverId
            name                  = $vm.Name
            hostname              = $hostname
            type                  = 'azure-vm'
            location              = $vm.Location
            resource_group        = $vm.ResourceGroupName
            subscription          = $subscriptionName
            subscription_id       = $subscriptionId
            os                    = $vmOs
            vm_size               = $vmSize
            status                = $powerState
            arc_status            = $null
            tags                  = if ($vm.Tags) { $vm.Tags } else { @{} }
            network_interface_ids = [System.Collections.Generic.List[string]]::new()
        }

        foreach ($nicRef in $vm.NetworkProfile.NetworkInterfaces) {
            $nic    = Get-AzNetworkInterface -ResourceId $nicRef.Id
            $nicId  = New-Id 'nic' $nic.Name
            $serverEntry.network_interface_ids.Add($nicId)

            $nicIpList   = [System.Collections.Generic.List[string]]::new()
            $nicSubnetId = $null

            foreach ($ipCfg in $nic.IpConfigurations) {
                $ips.Add([ordered]@{
                    address    = $ipCfg.PrivateIpAddress
                    type       = 'private'
                    nic_id     = $nicId
                    allocation = $ipCfg.PrivateIpAllocationMethod
                    version    = $ipCfg.PrivateIpAddressVersion
                })
                $nicIpList.Add($ipCfg.PrivateIpAddress)

                if ($ipCfg.PublicIpAddress) {
                    try {
                        $pubIp = Get-AzPublicIpAddress -ResourceId $ipCfg.PublicIpAddress.Id
                        if ($pubIp.IpAddress -and $pubIp.IpAddress -ne 'Not Assigned') {
                            $dnsLabel = $null
                            if ($pubIp.DnsSettings) { $dnsLabel = $pubIp.DnsSettings.DomainNameLabel }
                            $ips.Add([ordered]@{
                                address    = $pubIp.IpAddress
                                type       = 'public'
                                nic_id     = $nicId
                                allocation = $pubIp.PublicIpAllocationMethod
                                dns_label  = $dnsLabel
                            })
                            $nicIpList.Add($pubIp.IpAddress)
                        }
                    } catch {
                        Write-Warn "Could not resolve Public IP for NIC $($nic.Name): $_"
                    }
                }

                if ($ipCfg.Subnet -and $ipCfg.Subnet.Id) {
                    $subnetResourceId = $ipCfg.Subnet.Id
                    if (-not $subnetCache.ContainsKey($subnetResourceId)) {
                        try {
                            $parts    = $subnetResourceId -split '/'
                            $vnetRg   = $parts[4]
                            $vnetName = $parts[8]
                            $subName  = $parts[10]
                            $vnet     = Get-AzVirtualNetwork -ResourceGroupName $vnetRg -Name $vnetName
                            $subnet   = $vnet.Subnets | Where-Object { $_.Name -eq $subName }
                            $shortId  = New-Id 'sub' "$vnetName-$subName"
                            $nsgName  = $null
                            if ($subnet.NetworkSecurityGroup) { $nsgName = $subnet.NetworkSecurityGroup.Id.Split('/')[-1] }
                            $subnetEntry = [ordered]@{
                                id             = $shortId
                                name           = $subName
                                vnet           = $vnetName
                                address_prefix = ($subnet.AddressPrefix -join ', ')
                                resource_group = $vnetRg
                                nsg            = $nsgName
                            }
                            $subnetCache[$subnetResourceId] = $subnetEntry
                            $subnets.Add($subnetEntry)
                        } catch {
                            Write-Warn "Could not resolve subnet $subnetResourceId : $_"
                            $subnetCache[$subnetResourceId] = @{ id = $null }
                        }
                    }
                    $nicSubnetId = $subnetCache[$subnetResourceId].id
                    if ($nicSubnetId) {
                        $relations.Add([ordered]@{ from = $serverId; to = $nicSubnetId; type = 'connected-to' })
                    }
                }
            }

            $nicNsg = $null
            if ($nic.NetworkSecurityGroup) { $nicNsg = $nic.NetworkSecurityGroup.Id.Split('/')[-1] }
            $nics.Add([ordered]@{
                id             = $nicId
                name           = $nic.Name
                server_id      = $serverId
                ip_addresses   = @($nicIpList)
                mac_address    = $nic.MacAddress
                subnet_id      = $nicSubnetId
                nsg            = $nicNsg
                location       = $nic.Location
                resource_group = $nic.ResourceGroupName
            })
        }

        $servers.Add($serverEntry)
    }

    Write-Ok "Found $($servers.Count) Azure VM(s)"
    return @{ servers = @($servers); nics = @($nics); ips = @($ips); subnets = @($subnets); relations = @($relations) }
}

# - Phase 1: Collect Azure Arc ------------------------
function Get-AzureArcInventory {
    param([string[]]$RgFilter)

    Write-Step 'Collecting Azure Arc servers...'

    $servers = [System.Collections.Generic.List[object]]::new()
    $ips     = [System.Collections.Generic.List[object]]::new()

    $subscriptionName = (Get-AzContext).Subscription.Name
    $subscriptionId   = (Get-AzContext).Subscription.Id

    try {
        if ($RgFilter) {
            $arcMachines = $RgFilter | ForEach-Object { Get-AzConnectedMachine -ResourceGroupName $_ }
        } else {
            $arcMachines = Get-AzConnectedMachine
        }
    } catch {
        Write-Warn "Arc collection skipped: $_"
        return @{ servers = @(); ips = @() }
    }

    foreach ($arc in $arcMachines) {
        $serverId    = New-Id 'arc' $arc.Name
        $ipList      = [System.Collections.Generic.List[string]]::new()
        $arcHostname = $arc.Name
        if ($arc.MachineFqdn) { $arcHostname = $arc.MachineFqdn }
        $lastHb = $null
        if ($arc.LastStatusChange) { $lastHb = $arc.LastStatusChange.ToString('o') }

        if ($arc.DetectedProperties -and $arc.DetectedProperties.ipAddresses) {
            foreach ($ip in $arc.DetectedProperties.ipAddresses) {
                $ips.Add([ordered]@{ address = $ip; type = 'private'; nic_id = $null; server_id = $serverId; source = 'arc-detected' })
                $ipList.Add($ip)
            }
        }

        $servers.Add([ordered]@{
            id              = $serverId
            name            = $arc.Name
            hostname        = $arcHostname
            type            = 'arc'
            location        = $arc.Location
            resource_group  = $arc.ResourceGroupName
            subscription    = $subscriptionName
            subscription_id = $subscriptionId
            os              = $arc.OsType
            os_name         = $arc.OsName
            os_version      = $arc.OsVersion
            status          = $arc.Status
            arc_status      = $arc.Status
            last_heartbeat  = $lastHb
            tags            = if ($arc.Tag) { $arc.Tag } else { @{} }
            ip_addresses    = @($ipList)
            network_interface_ids = @()
        })
    }

    Write-Ok "Found $($servers.Count) Azure Arc server(s)"
    return @{ servers = @($servers); ips = @($ips) }
}

# - Phase 2: Local read-only WinRM queries ------------------
function Get-LocalVmInventory {
    param([array]$ServerList)

    Write-Step "Running local read-only WinRM queries on $($ServerList.Count) server(s)..."

    $readOnlyScript = {
        $winFeatures = @()
        if (Get-Command Get-WindowsFeature -ErrorAction SilentlyContinue) {
            $winFeatures = Get-WindowsFeature | Where-Object { $_.InstallState -eq 'Installed' } | Select-Object Name, DisplayName
        }
        [ordered]@{
            fqdn             = [System.Net.Dns]::GetHostEntry('localhost').HostName
            os_info          = Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber, OSArchitecture, LastBootUpTime
            cpu_info         = Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, NumberOfLogicalProcessors
            mem_gb           = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
            ip_config        = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.InterfaceAlias -notmatch 'Loopback' } | Select-Object InterfaceAlias, IPAddress, PrefixLength, AddressState
            routes           = Get-NetRoute -AddressFamily IPv4 | Select-Object DestinationPrefix, NextHop, RouteMetric, InterfaceAlias
            running_services = Get-Service | Where-Object { $_.Status -eq 'Running' } | Select-Object Name, DisplayName, StartType
            tcp_established  = Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue | Select-Object LocalAddress, LocalPort, RemoteAddress, RemotePort, OwningProcess
            windows_features = $winFeatures
        }
    }

    $results = @{}
    foreach ($server in $ServerList) {
        $target = $server.name
        if ($server.hostname) { $target = $server.hostname }
        if (-not $target) { continue }
        try {
            Write-Step "  Querying $target..."
            $data = Invoke-Command -ComputerName $target -ScriptBlock $readOnlyScript -ErrorAction Stop
            $results[$server.id] = $data
            Write-Ok "  $target - ok"
        } catch {
            Write-Warn "  $target - unreachable or WinRM unavailable: $_"
            $results[$server.id] = [ordered]@{ error = $_.ToString() }
        }
    }
    return $results
}

# - Phase 3: Merge local data into server entries ---------------
function Merge-LocalData {
    param([array]$Servers, [hashtable]$LocalData)
    foreach ($server in $Servers) {
        if (-not $LocalData.ContainsKey($server.id)) { continue }
        $local = $LocalData[$server.id]
        if ($local.error) { $server['local_query_error'] = $local.error; continue }
        if ($local.fqdn) { $server['hostname'] = $local.fqdn }
        $server['os_info']          = $local.os_info
        $server['cpu_info']         = $local.cpu_info
        $server['mem_gb']           = $local.mem_gb
        $server['routes']           = $local.routes
        $server['running_services'] = $local.running_services
        $server['tcp_established']  = $local.tcp_established
        if ($local.windows_features) { $server['windows_features'] = $local.windows_features }
    }
    return $Servers
}

# - Phase 4: Export ------------------------------
function Export-Inventory {
    param([hashtable]$Inventory, [string]$OutputPath, [switch]$ExportCsv)

    if (-not (Test-Path $OutputPath)) { New-Item -ItemType Directory -Path $OutputPath | Out-Null }

    $timestamp  = Get-Date -Format 'yyyyMMdd_HHmmss'
    $jsonFile   = Join-Path $OutputPath "cardbox_inventory_$timestamp.json"
    $latestJson = Join-Path $OutputPath 'cardbox_inventory_latest.json'
    $json = $Inventory | ConvertTo-Json -Depth 20
    $json | Set-Content -Path $jsonFile    -Encoding UTF8
    $json | Set-Content -Path $latestJson  -Encoding UTF8
    Write-Ok "JSON  -> $jsonFile"
    Write-Ok "JSON  -> $latestJson"

    if ($ExportCsv) {
        $csvServers = Join-Path $OutputPath "cardbox_servers_$timestamp.csv"
        $Inventory.servers | ForEach-Object {
            [PSCustomObject]@{ id=$_.id; name=$_.name; hostname=$_.hostname; type=$_.type; location=$_.location; resource_group=$_.resource_group; subscription=$_.subscription; os=$_.os; status=$_.status; arc_status=$_.arc_status }
        } | Export-Csv -Path $csvServers -NoTypeInformation -Encoding UTF8
        Write-Ok "CSV   -> $csvServers"

        $csvIps = Join-Path $OutputPath "cardbox_ips_$timestamp.csv"
        $Inventory.ip_addresses | ForEach-Object { [PSCustomObject]$_ } | Export-Csv -Path $csvIps -NoTypeInformation -Encoding UTF8
        Write-Ok "CSV   -> $csvIps"
    }

    return $jsonFile
}

# ---------------------------------------
#  MAIN
# ---------------------------------------
Write-Host ''
Write-Host '  +=================================================='  -ForegroundColor Cyan
Write-Host '  |  Cardbox Infrastructure Discovery  v1.1        |'  -ForegroundColor Cyan
Write-Host '  |  Mode: READ-ONLY  -  No changes will be made   |'  -ForegroundColor Cyan
Write-Host '  +=================================================='  -ForegroundColor Cyan
Write-Host ''

Write-Step 'Checking Azure context...'
if ($TenantId) {
    Write-Step "Connecting to tenant $TenantId (MFA browser window will open)..."
    $connectParams = @{ TenantId = $TenantId }
    if ($SubscriptionId) { $connectParams['SubscriptionId'] = $SubscriptionId }
    Connect-AzAccount @connectParams | Out-Null
} else {
    $ctx = Get-AzContext
    if (-not $ctx -or -not $ctx.Account) {
        Write-Step 'No active session - starting Connect-AzAccount...'
        Connect-AzAccount | Out-Null
    }
}
$ctx = Get-AzContext
if (-not $ctx -or -not $ctx.Account) { Write-Host '  [ERR] Login failed.' -ForegroundColor Red; exit 1 }
Write-Ok "Connected: $($ctx.Account)  |  Subscription: $($ctx.Subscription.Name)  |  Tenant: $($ctx.Tenant.Id)"

if ($SubscriptionId) {
    Set-AzContext -SubscriptionId $SubscriptionId | Out-Null
    Write-Ok "Active subscription: $((Get-AzContext).Subscription.Name)"
}

$azData  = Get-AzureVmInventory  -RgFilter $ResourceGroupFilter
$arcData = Get-AzureArcInventory -RgFilter $ResourceGroupFilter

$allServers   = @($azData.servers)   + @($arcData.servers)
$allNics      = @($azData.nics)
$allIps       = @($azData.ips)       + @($arcData.ips)
$allSubnets   = $azData.subnets | Group-Object id | ForEach-Object { $_.Group[0] }
$allRelations = @($azData.relations)

if ($IncludeLocalQueries -and $allServers.Count -gt 0) {
    $localData  = Get-LocalVmInventory -ServerList $allServers
    $allServers = Merge-LocalData -Servers $allServers -LocalData $localData
}

$inventory = [ordered]@{
    timestamp          = (Get-Date -Format 'o')
    collector          = 'cardbox-infrastructure-discovery v1.1'
    sources            = @(
        [ordered]@{ type = 'azure-vm';  count = $azData.servers.Count  }
        [ordered]@{ type = 'azure-arc'; count = $arcData.servers.Count }
    )
    servers            = $allServers
    network_interfaces = $allNics
    ip_addresses       = $allIps
    subnets            = @($allSubnets)
    relationships      = $allRelations
    firewall_context   = @()
}

Write-Host ''
Write-Step 'Exporting...'
$outFile = Export-Inventory -Inventory $inventory -OutputPath $OutputPath -ExportCsv:$ExportCsv

Write-Host ''
Write-Host '  - Summary ---------------------' -ForegroundColor DarkGray
Write-Host "  Servers       : $($allServers.Count)"      -ForegroundColor White
Write-Host "    Azure VMs   : $($azData.servers.Count)"  -ForegroundColor White
Write-Host "    Azure Arc   : $($arcData.servers.Count)" -ForegroundColor White
Write-Host "  NICs          : $($allNics.Count)"         -ForegroundColor White
Write-Host "  IP addresses  : $($allIps.Count)"          -ForegroundColor White
Write-Host "  Subnets       : $(@($allSubnets).Count)"   -ForegroundColor White
Write-Host "  Relationships : $($allRelations.Count)"    -ForegroundColor White
Write-Host "  Output        : $outFile"                  -ForegroundColor Green
Write-Host ''
