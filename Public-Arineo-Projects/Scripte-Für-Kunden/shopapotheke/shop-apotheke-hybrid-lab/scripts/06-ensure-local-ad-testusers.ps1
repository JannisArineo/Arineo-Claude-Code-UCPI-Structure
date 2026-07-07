#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)] [string] $DomainName,
    [Parameter(Mandatory)] [string] $UsersJson
)

$ErrorActionPreference = 'Stop'

Import-Module ActiveDirectory

$users = $UsersJson | ConvertFrom-Json
$domainDn = (Get-ADDomain).DistinguishedName
$labUsersOu = "OU=LabUsers,$domainDn"
$results = @()

if (-not (Get-ADOrganizationalUnit -LDAPFilter '(ou=LabUsers)' -SearchBase $domainDn -SearchScope OneLevel -ErrorAction SilentlyContinue)) {
    New-ADOrganizationalUnit -Name 'LabUsers' -Path $domainDn -ProtectedFromAccidentalDeletion $false
}

foreach ($user in $users) {
    $samAccountName = [string]$user.SamAccountName
    if ($samAccountName.Length -gt 20) {
        throw "SamAccountName '$samAccountName' ist laenger als 20 Zeichen."
    }

    $securePassword = ConvertTo-SecureString $user.Password -AsPlainText -Force
    $existing = Get-ADUser -Filter "SamAccountName -eq '$samAccountName'" -ErrorAction SilentlyContinue

    if ($existing) {
        Set-ADAccountPassword -Identity $existing -Reset -NewPassword $securePassword
        Set-ADUser -Identity $existing `
            -GivenName $user.FirstName `
            -Surname $user.LastName `
            -UserPrincipalName "$samAccountName@$DomainName" `
            -ChangePasswordAtLogon $false
        Enable-ADAccount -Identity $existing
        if ($existing.DistinguishedName -notlike "*,$labUsersOu") {
            Move-ADObject -Identity $existing.DistinguishedName -TargetPath $labUsersOu
        }
        $action = 'Updated'
    } else {
        New-ADUser `
            -Name "$($user.FirstName) $($user.LastName)" `
            -GivenName $user.FirstName `
            -Surname $user.LastName `
            -SamAccountName $samAccountName `
            -UserPrincipalName "$samAccountName@$DomainName" `
            -Path $labUsersOu `
            -AccountPassword $securePassword `
            -Enabled $true `
            -ChangePasswordAtLogon $false `
            -PasswordNeverExpires $false
        $action = 'Created'
    }

    $results += [PSCustomObject]@{
        SamAccountName    = $samAccountName
        UserPrincipalName = "$samAccountName@$DomainName"
        Action            = $action
    }
}

$results | ConvertTo-Json -Depth 3
