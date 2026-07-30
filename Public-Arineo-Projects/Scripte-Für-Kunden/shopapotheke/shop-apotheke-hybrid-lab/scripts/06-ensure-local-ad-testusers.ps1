#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)] [string] $DomainName,
    [Parameter(Mandatory)] [string] $UsersJson,
    [string] $UpnSuffix,
    [string] $AdminUserName
)

$ErrorActionPreference = 'Stop'

Import-Module ActiveDirectory

if (-not $UpnSuffix) { $UpnSuffix = $DomainName }

# Alternate UPN-Suffix am Forest registrieren, falls dieser vom internen AD-DNS-Namen
# abweicht (z.B. echte, verifizierte Cloud-Domain statt der lokalen .local-Domain).
# Idempotent: Set-ADForest -UPNSuffixes ADD ignoriert bereits vorhandene Eintraege nicht,
# deshalb vorher pruefen.
if ($UpnSuffix -ne $DomainName) {
    $forest = Get-ADForest
    if ($forest.UPNSuffixes -notcontains $UpnSuffix) {
        Set-ADForest -Identity $forest.Name -UPNSuffixes @{Add = $UpnSuffix}
    }
}

# Der Domain-Admin-Account (entstanden aus adminUsername beim Forest-Aufbau) bekommt beim
# Promoten einen UPN mit dem internen AD-DNS-Namen. Auf den echten UpnSuffix nachziehen,
# damit er beim Entra-Connect-Sync denselben, verifizierten Login-Namen bekommt wie die
# Testuser, statt auf die Tenant-Standarddomain (onmicrosoft.com) zu fallen.
if ($AdminUserName -and $UpnSuffix -ne $DomainName) {
    $adminAccount = Get-ADUser -Filter "SamAccountName -eq '$AdminUserName'" -ErrorAction SilentlyContinue
    if ($adminAccount) {
        Set-ADUser -Identity $adminAccount -UserPrincipalName "$AdminUserName@$UpnSuffix"
    }
}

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
            -UserPrincipalName "$samAccountName@$UpnSuffix" `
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
            -UserPrincipalName "$samAccountName@$UpnSuffix" `
            -Path $labUsersOu `
            -AccountPassword $securePassword `
            -Enabled $true `
            -ChangePasswordAtLogon $false `
            -PasswordNeverExpires $false
        $action = 'Created'
    }

    $results += [PSCustomObject]@{
        SamAccountName    = $samAccountName
        UserPrincipalName = "$samAccountName@$UpnSuffix"
        Action            = $action
    }
}

$results | ConvertTo-Json -Depth 3
