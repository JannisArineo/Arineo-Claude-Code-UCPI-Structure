#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)] [string] $DomainName,
    [Parameter(Mandatory)] [string] $DomainNetbios,
    [Parameter(Mandatory)] [SecureString] $SafeModePassword
)

Install-WindowsFeature -Name AD-Domain-Services, DNS -IncludeManagementTools

Import-Module ADDSDeployment

Install-ADDSForest `
    -DomainName $DomainName `
    -DomainNetbiosName $DomainNetbios `
    -SafeModeAdministratorPassword $SafeModePassword `
    -InstallDns `
    -Force `
    -NoRebootOnCompletion:$false
