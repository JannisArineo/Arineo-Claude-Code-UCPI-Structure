#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory)] [string] $DomainName,
    [Parameter(Mandatory)] [string] $UsersJson
)

$users = $UsersJson | ConvertFrom-Json
$domainDn = (Get-ADDomain).DistinguishedName
$labUsersOu = "OU=LabUsers,$domainDn"

if (-not (Get-ADOrganizationalUnit -LDAPFilter '(ou=LabUsers)' -SearchBase $domainDn -SearchScope OneLevel -ErrorAction SilentlyContinue)) {
    New-ADOrganizationalUnit -Name 'LabUsers' -Path $domainDn -ProtectedFromAccidentalDeletion $false
    Write-Host "OU angelegt: $labUsersOu"
}

foreach ($user in $users) {
    $existing = Get-ADUser -Filter "SamAccountName -eq '$($user.SamAccountName)'" -ErrorAction SilentlyContinue
    if ($existing) {
        Write-Host "Vorhanden: $($user.SamAccountName)@$DomainName"
        continue
    }

    $securePassword = ConvertTo-SecureString $user.Password -AsPlainText -Force

    New-ADUser `
        -Name "$($user.FirstName) $($user.LastName)" `
        -GivenName $user.FirstName `
        -Surname $user.LastName `
        -SamAccountName $user.SamAccountName `
        -UserPrincipalName "$($user.SamAccountName)@$DomainName" `
        -Path $labUsersOu `
        -AccountPassword $securePassword `
        -Enabled $true `
        -ChangePasswordAtLogon $true `
        -PasswordNeverExpires $false

    Write-Host "Erstellt: $($user.SamAccountName)@$DomainName"
}

Write-Host "$($users.Count) Testuser angelegt."
