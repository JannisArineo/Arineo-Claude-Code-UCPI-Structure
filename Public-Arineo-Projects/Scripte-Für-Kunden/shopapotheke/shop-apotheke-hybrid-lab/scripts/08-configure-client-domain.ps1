#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)] [string] $DomainName,
    [Parameter(Mandatory)] [string] $DomainNetbios,
    [Parameter(Mandatory)] [string] $DcIp,
    [Parameter(Mandatory)] [string] $JoinUserName,
    [Parameter(Mandatory)] [string] $JoinPassword
)

$ErrorActionPreference = 'Stop'

$adapters = Get-NetAdapter | Where-Object { $_.Status -eq 'Up' }
foreach ($adapter in $adapters) {
    Set-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -ServerAddresses $DcIp
}
Clear-DnsClientCache

$cs = Get-CimInstance Win32_ComputerSystem
if ($cs.PartOfDomain -and $cs.Domain -ieq $DomainName) {
    [PSCustomObject]@{
        Status       = 'AlreadyJoined'
        ComputerName = $env:COMPUTERNAME
        Domain       = $cs.Domain
        DnsServer    = $DcIp
    } | ConvertTo-Json
    exit 0
}

$securePassword = ConvertTo-SecureString $JoinPassword -AsPlainText -Force
$credential = [PSCredential]::new("$DomainNetbios\$JoinUserName", $securePassword)

Add-Computer -DomainName $DomainName -Credential $credential -Force -WarningAction SilentlyContinue

[PSCustomObject]@{
    Status       = 'JoinedPendingRestart'
    ComputerName = $env:COMPUTERNAME
    Domain       = $DomainName
    DnsServer    = $DcIp
} | ConvertTo-Json
