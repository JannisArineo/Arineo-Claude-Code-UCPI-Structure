param(
    [Parameter(Mandatory)] [string] $TenantId,
    [Parameter(Mandatory)] [string] $CustomerName,
    [Parameter(Mandatory)] [string] $DomainName,
    [Parameter(Mandatory)] [bool]   $MfaForAll,
    [Parameter(Mandatory)] [int]    $AdminSessionHours,
    [Parameter(Mandatory)] [int]    $UserSessionHours
)

$graphUri = "https://graph.microsoft.com/v1.0/identity/conditionalAccess/policies"
$dcSuffix = 'DC=' + ($DomainName -split '\.' -join ',DC=')
$groupName = "LAB-Users-$CustomerName"

# ── Guardrail: dedizierte Gruppe nur mit den fuer DIESES Lab per Sync erstellten
#    Usern. CA-Policies duerfen sich NIE auf "All" oder tenant-weite Rollen beziehen -
#    sonst treffen sie jeden User im Tenant, nicht nur dieses Lab (siehe Vorfall vom
#    06.07.2026: versehentlich tenant-weites MFA fuer alle 560 User erzwungen).
Write-Host "Ermittle per Sync erstellte User fuer Domain '$dcSuffix' ..."
$syncedJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/users?`$filter=onPremisesSyncEnabled eq true&`$select=id,userPrincipalName,onPremisesDistinguishedName" -o json
if ($LASTEXITCODE -ne 0) {
    throw "Synced User konnten nicht gelesen werden (az rest ExitCode $LASTEXITCODE)."
}
$labUsers = (($syncedJson | ConvertFrom-Json).value) |
    Where-Object { $_.onPremisesDistinguishedName -and $_.onPremisesDistinguishedName -like "*$dcSuffix" }

if ($labUsers.Count -eq 0) {
    throw "Keine per Sync erstellten User fuer Domain '$dcSuffix' gefunden. CA Policies wuerden sonst niemanden oder (im Fehlerfall) den falschen Scope treffen - Abbruch."
}
Write-Host "$($labUsers.Count) Lab-User gefunden fuer Gruppe '$groupName'."

function Ensure-LabGroup {
    param(
        [Parameter(Mandatory)] [string]   $Name,
        [Parameter(Mandatory)] [string]   $Description,
        [Parameter(Mandatory)] [object[]] $Members
    )

    $existingGroupJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/groups?`$filter=displayName eq '$Name'&`$select=id" -o json
    if ($LASTEXITCODE -ne 0) {
        throw "Gruppen-Lookup fuer '$Name' fehlgeschlagen (az rest ExitCode $LASTEXITCODE)."
    }
    $existingGroup = ($existingGroupJson | ConvertFrom-Json).value | Select-Object -First 1

    if ($existingGroup) {
        $groupId = $existingGroup.id
        Write-Host "Gruppe '$Name' existiert bereits ($groupId)."
    }
    else {
        $tmpGroupBody = [System.IO.Path]::GetTempFileName()
        try {
            @{
                displayName     = $Name
                mailEnabled     = $false
                mailNickname    = ($Name -replace '[^a-zA-Z0-9]', '')
                securityEnabled = $true
                description     = $Description
            } | ConvertTo-Json | Set-Content -Path $tmpGroupBody -Encoding UTF8
            $groupResult = az rest --method post --uri "https://graph.microsoft.com/v1.0/groups" --body "@$tmpGroupBody" --headers "Content-Type=application/json" -o json
            if ($LASTEXITCODE -ne 0) {
                throw "Gruppe '$Name' konnte nicht erstellt werden (az rest ExitCode $LASTEXITCODE)."
            }
            $groupId = ($groupResult | ConvertFrom-Json).id
            Write-Host "Gruppe '$Name' erstellt ($groupId)."
        }
        finally {
            Remove-Item -Path $tmpGroupBody -Force -ErrorAction SilentlyContinue
        }
    }

    $currentMembersJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/groups/$groupId/members?`$select=id" -o json
    if ($LASTEXITCODE -ne 0) {
        throw "Gruppenmitglieder von '$Name' konnten nicht gelesen werden (az rest ExitCode $LASTEXITCODE)."
    }
    $currentMemberIds = ($currentMembersJson | ConvertFrom-Json).value.id

    foreach ($u in $Members) {
        if ($currentMemberIds -contains $u.id) {
            continue
        }
        $tmpMemberBody = [System.IO.Path]::GetTempFileName()
        try {
            @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($u.id)" } |
                ConvertTo-Json | Set-Content -Path $tmpMemberBody -Encoding UTF8
            az rest --method post --uri "https://graph.microsoft.com/v1.0/groups/$groupId/members/`$ref" --body "@$tmpMemberBody" --headers "Content-Type=application/json" | Out-Null
            if ($LASTEXITCODE -eq 0) {
                Write-Host "  + $($u.userPrincipalName) zur Gruppe '$Name' hinzugefuegt."
            }
            else {
                Write-Host "  FEHLER beim Hinzufuegen zu '$Name': $($u.userPrincipalName)" -ForegroundColor Red
            }
        }
        finally {
            Remove-Item -Path $tmpMemberBody -Force -ErrorAction SilentlyContinue
        }
    }

    return $groupId
}

# ── Lab-Users-Gruppe: alle per Sync erstellten Testuser ─────────────────────────
$groupId = Ensure-LabGroup -Name $groupName -Description "Automatisch erstellt durch hybrid-lab deploy.ps1 - nur Testuser aus $DomainName" -Members $labUsers

# ── Lab-Admins-Gruppe: EIN dediziertes Testkonto als "Admin"-Persona -────────────
# Guardrail: das ist KEINE echte Entra-Rolle (Global Administrator o.ae.) und
# betrifft nie echte Tenant-Admins - nur ein per Sync erstellter Lab-Testuser wird
# hier als Stellvertreter fuer die "Admin Session 4h"-Anforderung genutzt. Eine
# echte rollenbasierte Policy auf Global Administrators wuerde reale, produktive
# Admin-Konten treffen (siehe Guardrail-Kommentar oben zum Vorfall vom 06.07.2026).
$adminGroupName = "LAB-Admins-$CustomerName"
$labAdminUsers = @($labUsers | Select-Object -First 1)
$adminGroupId = Ensure-LabGroup -Name $adminGroupName -Description "Automatisch erstellt durch hybrid-lab deploy.ps1 - Test-Admin-Persona (KEINE echte Entra-Rolle) aus $DomainName" -Members $labAdminUsers

# ── CA Policies, ausschliesslich gescoped auf die Lab-Gruppen ───────────────────
$existingPoliciesJson = az rest --method get --uri "$graphUri`?`$select=displayName" -o json
if ($LASTEXITCODE -ne 0) {
    throw "Bestehende CA Policies konnten nicht gelesen werden (az rest ExitCode $LASTEXITCODE)."
}
$existingPolicyNames = ($existingPoliciesJson | ConvertFrom-Json).value.displayName

function New-CaPolicy {
    param(
        [Parameter(Mandatory)] [string] $Name,
        [Parameter(Mandatory)] [hashtable] $Body
    )

    if ($existingPolicyNames -contains $Name) {
        Write-Host "CA Policy '$Name' existiert bereits, wird uebersprungen."
        return
    }

    $tmpBody = [System.IO.Path]::GetTempFileName()
    try {
        $Body | ConvertTo-Json -Depth 10 | Set-Content -Path $tmpBody -Encoding UTF8
        az rest --method post --uri $graphUri --body "@$tmpBody" --headers "Content-Type=application/json" | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "CA Policy '$Name' konnte nicht erstellt werden (az rest ExitCode $LASTEXITCODE)."
        }
        Write-Host "CA Policy '$Name' erstellt."
    }
    finally {
        Remove-Item -Path $tmpBody -Force -ErrorAction SilentlyContinue
    }
}

if ($MfaForAll) {
    New-CaPolicy -Name "LAB - MFA fuer $CustomerName Testuser" -Body @{
        displayName = "LAB - MFA fuer $CustomerName Testuser"
        state       = "enabled"
        conditions  = @{
            users        = @{ includeGroups = @($groupId) }
            applications = @{ includeApplications = @("All") }
        }
        grantControls = @{
            operator        = "OR"
            builtInControls = @("mfa")
        }
    }
}

# Admin-Session-Policy: gescoped auf die Lab-Admins-Gruppe (Test-Persona, siehe
# Guardrail-Kommentar oben) statt auf eine echte Entra-Rolle wie Global Administrator -
# so bleibt der Blast-Radius auf das Lab beschraenkt.
New-CaPolicy -Name "LAB - Admin Session $AdminSessionHours Stunden ($CustomerName)" -Body @{
    displayName = "LAB - Admin Session $AdminSessionHours Stunden ($CustomerName)"
    state       = "enabled"
    conditions  = @{
        users        = @{ includeGroups = @($adminGroupId) }
        applications = @{ includeApplications = @("All") }
    }
    sessionControls = @{
        signInFrequency = @{
            value              = $AdminSessionHours
            type               = "hours"
            isEnabled          = $true
            authenticationType = "primaryAndSecondaryAuthentication"
            frequencyInterval  = "timeBased"
        }
    }
}

New-CaPolicy -Name "LAB - Session $UserSessionHours Stunden ($CustomerName)" -Body @{
    displayName = "LAB - Session $UserSessionHours Stunden ($CustomerName)"
    state       = "enabled"
    conditions  = @{
        users        = @{ includeGroups = @($groupId) }
        applications = @{ includeApplications = @("All") }
    }
    sessionControls = @{
        signInFrequency = @{
            value              = $UserSessionHours
            type               = "hours"
            isEnabled          = $true
            authenticationType = "primaryAndSecondaryAuthentication"
            frequencyInterval  = "timeBased"
        }
    }
}
