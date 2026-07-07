#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)] [string] $UserName,
    [Parameter(Mandatory)] [string] $Password
)

$ErrorActionPreference = 'Stop'

Import-Module ActiveDirectory

$domainDn = (Get-ADDomain).DistinguishedName
$ou = "OU=LabServiceAccounts,$domainDn"
$securePassword = ConvertTo-SecureString $Password -AsPlainText -Force

if (-not (Get-ADOrganizationalUnit -LDAPFilter '(ou=LabServiceAccounts)' -SearchBase $domainDn -SearchScope OneLevel -ErrorAction SilentlyContinue)) {
    New-ADOrganizationalUnit -Name 'LabServiceAccounts' -Path $domainDn -ProtectedFromAccidentalDeletion $false
}

$existing = Get-ADUser -Filter "SamAccountName -eq '$UserName'" -ErrorAction SilentlyContinue
if ($existing) {
    Set-ADAccountPassword -Identity $existing -Reset -NewPassword $securePassword
    Set-ADUser -Identity $existing -PasswordNeverExpires $true
    Enable-ADAccount -Identity $existing
    $action = 'Updated'
} else {
    New-ADUser `
        -Name 'Lab Domain Join Account' `
        -SamAccountName $UserName `
        -UserPrincipalName "$UserName@$((Get-ADDomain).DNSRoot)" `
        -Path $ou `
        -AccountPassword $securePassword `
        -Enabled $true `
        -PasswordNeverExpires $true
    $action = 'Created'
}

$member = Get-ADGroupMember -Identity 'Domain Admins' -Recursive | Where-Object {
    $_.SamAccountName -eq $UserName
}
if (-not $member) {
    Add-ADGroupMember -Identity 'Domain Admins' -Members $UserName
}

[PSCustomObject]@{
    UserName = $UserName
    Action   = $action
    Group    = 'Domain Admins'
} | ConvertTo-Json
