#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)] [string] $DomainName,
    [Parameter(Mandatory)] [string] $TestUserSam,
    [Parameter(Mandatory)] [string] $TestUserPassword,
    [Parameter(Mandatory)] [string] $DcIp
)

$ErrorActionPreference = 'Stop'

$cs = Get-CimInstance Win32_ComputerSystem
if (-not $cs.PartOfDomain -or $cs.Domain -ine $DomainName) {
    throw "Client ist nicht in Domain '$DomainName' (aktueller Wert: '$($cs.Domain)')."
}

Add-Type -AssemblyName System.DirectoryServices.AccountManagement
$context = [System.DirectoryServices.AccountManagement.PrincipalContext]::new(
    [System.DirectoryServices.AccountManagement.ContextType]::Domain,
    $DomainName
)
$credentialOk = $context.ValidateCredentials($TestUserSam, $TestUserPassword)
if (-not $credentialOk) {
    throw "Credential validation fehlgeschlagen fuer '$TestUserSam@$DomainName'."
}

$portResults = foreach ($port in 53, 88, 389, 445) {
    $result = Test-NetConnection -ComputerName $DcIp -Port $port -WarningAction SilentlyContinue
    [PSCustomObject]@{
        Port = $port
        Tcp  = [bool]$result.TcpTestSucceeded
    }
}

$termService = Get-Service TermService
$rdpListener = [bool](Get-NetTCPConnection -LocalPort 3389 -State Listen -ErrorAction SilentlyContinue)

[PSCustomObject]@{
    ComputerName         = $env:COMPUTERNAME
    Domain               = $cs.Domain
    CredentialValidation = $credentialOk
    TestedUser           = "$TestUserSam@$DomainName"
    DcPorts              = $portResults
    TermService          = $termService.Status.ToString()
    RdpListener          = $rdpListener
} | ConvertTo-Json -Depth 5
