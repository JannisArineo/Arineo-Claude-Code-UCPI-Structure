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

# ── Gruppe sicherstellen ────────────────────────────────────────────────────────
$existingGroupJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/groups?`$filter=displayName eq '$groupName'&`$select=id" -o json
if ($LASTEXITCODE -ne 0) {
    throw "Gruppen-Lookup fehlgeschlagen (az rest ExitCode $LASTEXITCODE)."
}
$existingGroup = ($existingGroupJson | ConvertFrom-Json).value | Select-Object -First 1

if ($existingGroup) {
    $groupId = $existingGroup.id
    Write-Host "Gruppe '$groupName' existiert bereits ($groupId)."
}
else {
    $tmpGroupBody = [System.IO.Path]::GetTempFileName()
    try {
        @{
            displayName     = $groupName
            mailEnabled     = $false
            mailNickname    = ($groupName -replace '[^a-zA-Z0-9]', '')
            securityEnabled = $true
            description     = "Automatisch erstellt durch hybrid-lab deploy.ps1 - nur Testuser aus $DomainName"
        } | ConvertTo-Json | Set-Content -Path $tmpGroupBody -Encoding UTF8
        $groupResult = az rest --method post --uri "https://graph.microsoft.com/v1.0/groups" --body "@$tmpGroupBody" --headers "Content-Type=application/json" -o json
        if ($LASTEXITCODE -ne 0) {
            throw "Gruppe '$groupName' konnte nicht erstellt werden (az rest ExitCode $LASTEXITCODE)."
        }
        $groupId = ($groupResult | ConvertFrom-Json).id
        Write-Host "Gruppe '$groupName' erstellt ($groupId)."
    }
    finally {
        Remove-Item -Path $tmpGroupBody -Force -ErrorAction SilentlyContinue
    }
}

# ── Mitgliedschaft sicherstellen (nur hinzufuegen, was fehlt) ───────────────────
$currentMembersJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/groups/$groupId/members?`$select=id" -o json
if ($LASTEXITCODE -ne 0) {
    throw "Gruppenmitglieder konnten nicht gelesen werden (az rest ExitCode $LASTEXITCODE)."
}
$currentMemberIds = ($currentMembersJson | ConvertFrom-Json).value.id

foreach ($u in $labUsers) {
    if ($currentMemberIds -contains $u.id) {
        continue
    }
    $tmpMemberBody = [System.IO.Path]::GetTempFileName()
    try {
        @{ '@odata.id' = "https://graph.microsoft.com/v1.0/directoryObjects/$($u.id)" } |
            ConvertTo-Json | Set-Content -Path $tmpMemberBody -Encoding UTF8
        az rest --method post --uri "https://graph.microsoft.com/v1.0/groups/$groupId/members/`$ref" --body "@$tmpMemberBody" --headers "Content-Type=application/json" | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Write-Host "  + $($u.userPrincipalName) zur Gruppe hinzugefuegt."
        }
        else {
            Write-Host "  FEHLER beim Hinzufuegen: $($u.userPrincipalName)" -ForegroundColor Red
        }
    }
    finally {
        Remove-Item -Path $tmpMemberBody -Force -ErrorAction SilentlyContinue
    }
}

# ── CA Policies, ausschliesslich gescoped auf die Lab-Gruppe ────────────────────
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

# Kein separates Admin-vs-User-Session-Limit mehr: die Lab-Gruppe enthaelt nur
# synced Testuser ohne Entra-Rollen, eine rollenbasierte Admin-Unterscheidung wuerde
# sonst wieder auf echte, tenant-weite Global Administrators zugreifen muessen.
# $AdminSessionHours bleibt Parameter fuer Kompatibilitaet mit deploy.ps1, wird hier nicht verwendet.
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
