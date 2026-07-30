param(
    [string] $ParametersFile,
    [string] $TenantId,
    [string] $SubscriptionId,
    [SecureString] $AdminPassword,
    [SecureString] $SafeModePassword,
    [switch] $SkipEntraConnect,
    [switch] $SkipConditionalAccess
)

$ErrorActionPreference = 'Stop'
$env:DOTNET_SYSTEM_GLOBALIZATION_INVARIANT = '1'

function Step-Start {
    param([string]$Label)
    $script:stepSw = [System.Diagnostics.Stopwatch]::StartNew()
    Write-Host "$Label" -ForegroundColor Yellow
}

function Step-Done {
    param([string]$Label)
    $t = $script:stepSw.Elapsed.ToString('mm\:ss')
    Write-Host "$Label [$t]" -ForegroundColor Green
}

function Write-Status {
    param(
        [string] $Message,
        [ConsoleColor] $Color = 'Gray'
    )
    Write-Host "$(Get-Date -Format 'HH:mm:ss')  $Message" -ForegroundColor $Color
}

function Invoke-AzCliWithTimeout {
    param(
        [Parameter(Mandatory)] [string[]] $Arguments,
        [int] $TimeoutSeconds = 90,
        [switch] $AllowEmptyOutput
    )

    $job = Start-Job -ScriptBlock {
        param([string[]] $AzArguments)
        $output = & az @AzArguments 2>&1
        [PSCustomObject]@{
            ExitCode = $LASTEXITCODE
            Output   = (($output | Out-String).Trim())
        }
    } -ArgumentList (,$Arguments)

    try {
        if (-not (Wait-Job $job -Timeout $TimeoutSeconds)) {
            Stop-Job $job -ErrorAction SilentlyContinue
            throw "Azure CLI Timeout nach $TimeoutSeconds Sekunden: az $($Arguments -join ' ')"
        }

        $result = Receive-Job $job
        if ($result.ExitCode -ne 0) {
            throw "Azure CLI Fehler (ExitCode $($result.ExitCode)): az $($Arguments -join ' ')`n$result"
        }
        if (-not $AllowEmptyOutput -and [string]::IsNullOrWhiteSpace($result.Output)) {
            throw "Azure CLI lieferte keine Ausgabe: az $($Arguments -join ' ')"
        }

        return $result.Output
    }
    finally {
        Remove-Job $job -Force -ErrorAction SilentlyContinue
    }
}

function New-TempPowerShellScriptFile {
    param([string] $Script)

    $path = [System.IO.Path]::GetTempFileName() + '.ps1'
    Set-Content -LiteralPath $path -Value $Script -Encoding UTF8
    return $path
}

function Remove-TopLevelParamBlock {
    param([string] $Script)

    $lines = $Script -split "\r?\n"
    $paramStart = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $trimmed = $lines[$i].Trim()
        if (-not $trimmed -or $trimmed -like '#Requires*' -or $trimmed -like '#*') {
            continue
        }
        if ($trimmed -match '^param\s*\(') {
            $paramStart = $i
        }
        break
    }

    if ($paramStart -lt 0) {
        return $Script
    }

    $depth = 0
    $paramEnd = $paramStart
    for ($i = $paramStart; $i -lt $lines.Count; $i++) {
        $depth += ([regex]::Matches($lines[$i], '\(')).Count
        $depth -= ([regex]::Matches($lines[$i], '\)')).Count
        if ($depth -le 0) {
            $paramEnd = $i
            break
        }
    }

    $kept = @()
    if ($paramStart -gt 0) {
        $kept += $lines[0..($paramStart - 1)]
    }
    if ($paramEnd + 1 -lt $lines.Count) {
        $kept += $lines[($paramEnd + 1)..($lines.Count - 1)]
    }
    return ($kept -join [Environment]::NewLine)
}

function Convert-RunCommandParametersToPreamble {
    param([string[]] $Parameters = @())

    $lines = @()
    foreach ($parameter in $Parameters) {
        $parts = $parameter -split '=', 2
        if ($parts.Count -ne 2 -or $parts[0] -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
            throw "RunCommand-Parameter ist ungueltig: $parameter"
        }

        $name = $parts[0]
        $value = $parts[1]
        $base64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($value))
        $lines += "`$$name = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('$base64'))"
    }

    if ($lines.Count -eq 0) {
        return ''
    }

    return (($lines -join [Environment]::NewLine) + [Environment]::NewLine + [Environment]::NewLine)
}

function Invoke-AzVmCmd {
    param(
        [string] $RG,
        [string] $VM,
        [string] $Script,
        [int]    $TimeoutSeconds = 180
    )

    $tmpScript = New-TempPowerShellScriptFile -Script $Script
    try {
        $out = Invoke-AzCliWithTimeout -TimeoutSeconds $TimeoutSeconds -Arguments @(
            'vm', 'run-command', 'invoke',
            '--resource-group', $RG,
            '--name', $VM,
            '--command-id', 'RunPowerShellScript',
            '--scripts', "@$tmpScript",
            '--output', 'json'
        )
        return ($out | ConvertFrom-Json).value[0].message.Trim()
    }
    finally {
        Remove-Item -LiteralPath $tmpScript -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-AzVmRun {
    param(
        [string] $RG,
        [string] $VM,
        [string] $Script,
        [int]    $TimeoutSeconds = 600
    )

    $tmpScript = New-TempPowerShellScriptFile -Script $Script
    try {
        Invoke-AzCliWithTimeout -TimeoutSeconds $TimeoutSeconds -AllowEmptyOutput -Arguments @(
            'vm', 'run-command', 'invoke',
            '--resource-group', $RG,
            '--name', $VM,
            '--command-id', 'RunPowerShellScript',
            '--scripts', "@$tmpScript",
            '--output', 'none'
        ) | Out-Null
    }
    finally {
        Remove-Item -LiteralPath $tmpScript -Force -ErrorAction SilentlyContinue
    }
}

function Invoke-AzVmScriptFile {
    param(
        [string]   $RG,
        [string]   $VM,
        [string]   $Path,
        [string[]] $Parameters = @(),
        [int]      $TimeoutSeconds = 600
    )

    $scriptText = Get-Content -Raw $Path
    $scriptBody = Remove-TopLevelParamBlock -Script $scriptText
    $parameterPreamble = Convert-RunCommandParametersToPreamble -Parameters $Parameters
    $tmpScript = New-TempPowerShellScriptFile -Script ($parameterPreamble + $scriptBody)
    try {
        $azArgs = @(
            'vm', 'run-command', 'invoke',
            '--resource-group', $RG,
            '--name', $VM,
            '--command-id', 'RunPowerShellScript',
            '--scripts', "@$tmpScript",
            '--output', 'json'
        )

        $out = Invoke-AzCliWithTimeout -TimeoutSeconds $TimeoutSeconds -Arguments $azArgs
        return ($out | ConvertFrom-Json).value[0].message.Trim()
    }
    finally {
        Remove-Item -LiteralPath $tmpScript -Force -ErrorAction SilentlyContinue
    }
}

function Repair-AzVmRunCommand {
    param(
        [string] $RG,
        [string] $VM,
        [string] $Reason = 'RunCommand/VM-Agent nicht bereit'
    )

    Write-Status "$VM - Azure VM Agent Reapply wird gestartet ($Reason)" Yellow
    try {
        Invoke-AzCliWithTimeout -TimeoutSeconds 120 -AllowEmptyOutput -Arguments @(
            'vm', 'reapply',
            '--resource-group', $RG,
            '--name', $VM,
            '--output', 'none'
        ) | Out-Null
        Write-Status "$VM - Reapply abgeschlossen, warte kurz auf VM-Agent ..." Green
        Start-Sleep -Seconds 45
    }
    catch {
        Write-Status "$VM - Reapply nicht erfolgreich: $($_.Exception.Message)" Yellow
    }
}

function Restart-AzVmAndWait {
    param(
        [string] $RG,
        [string] $VM,
        [string] $Reason = 'RunCommand/VM-Agent nicht bereit',
        [int]    $TimeoutMinutes = 20
    )

    Write-Status "$VM - Azure-Neustart wird gestartet ($Reason)" Yellow
    Invoke-AzCliWithTimeout -TimeoutSeconds 60 -AllowEmptyOutput -Arguments @(
        'vm', 'restart',
        '--resource-group', $RG,
        '--name', $VM,
        '--no-wait',
        '--output', 'none'
    ) | Out-Null

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalMinutes -lt $TimeoutMinutes) {
        $powerState = Invoke-AzCliWithTimeout -TimeoutSeconds 60 -Arguments @(
            'vm', 'get-instance-view',
            '--resource-group', $RG,
            '--name', $VM,
            '--query', "instanceView.statuses[?starts_with(code, 'PowerState/')].code | [0]",
            '-o', 'tsv'
        )
        if ($powerState -eq 'PowerState/running') {
            Write-Status "$VM - nach Neustart wieder running nach $($sw.Elapsed.ToString('mm\:ss'))" Green
            Start-Sleep -Seconds 30
            return
        }

        if (-not $powerState) { $powerState = 'unbekannt' }
        Write-Status "$VM - Neustart laeuft seit $($sw.Elapsed.ToString('mm\:ss')) (PowerState: $powerState)"
        Start-Sleep -Seconds 20
    }

    throw "$VM - Neustart-Timeout nach $TimeoutMinutes Minuten."
}

function Get-TextPreview {
    param(
        [AllowNull()] [string] $Text,
        [int]                 $Lines = 10
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return '(leer)'
    }

    return (($Text -split '\r?\n') | Select-Object -First $Lines) -join "`n"
}

function ConvertFrom-RunCommandJson {
    param(
        [AllowNull()] [string] $Text,
        [string]               $Label = 'RunCommand JSON'
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        throw "$Label lieferte keine Ausgabe."
    }

    $trimmed = $Text.Trim()
    try {
        return $trimmed | ConvertFrom-Json -ErrorAction Stop
    }
    catch {
        $objectStart = $trimmed.IndexOf('{')
        $objectEnd   = $trimmed.LastIndexOf('}')
        $arrayStart  = $trimmed.IndexOf('[')
        $arrayEnd    = $trimmed.LastIndexOf(']')

        if ($objectStart -ge 0 -and $objectEnd -gt $objectStart) {
            $candidate = $trimmed.Substring($objectStart, $objectEnd - $objectStart + 1)
        }
        elseif ($arrayStart -ge 0 -and $arrayEnd -gt $arrayStart) {
            $candidate = $trimmed.Substring($arrayStart, $arrayEnd - $arrayStart + 1)
        }
        else {
            throw "$Label konnte nicht als JSON gelesen werden. Ausgabe:`n$(Get-TextPreview $trimmed 20)"
        }

        try {
            return $candidate | ConvertFrom-Json -ErrorAction Stop
        }
        catch {
            throw "$Label enthielt ungueltiges JSON. Ausgabe:`n$(Get-TextPreview $trimmed 20)"
        }
    }
}

function Convert-ToAccountPart {
    param([string] $Value)

    $normalized = $Value.ToLowerInvariant()
    $normalized = $normalized.Replace('ä', 'ae')
    $normalized = $normalized.Replace('ö', 'oe')
    $normalized = $normalized.Replace('ü', 'ue')
    $normalized = $normalized.Replace('ß', 'ss')
    return ($normalized -replace '[^a-z0-9-]', '')
}

function New-LabPassword {
    param([string] $Prefix = 'Lab')

    $chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'.ToCharArray()
    $random = -join (1..10 | ForEach-Object { $chars[(Get-Random -Minimum 0 -Maximum $chars.Length)] })
    return "$Prefix!2026-$random"
}

function New-SamAccountName {
    param(
        [string]    $FirstName,
        [string]    $LastName,
        [hashtable] $Seen
    )

    $first = Convert-ToAccountPart $FirstName
    $last  = Convert-ToAccountPart $LastName
    if (-not $first) { $first = 'user' }
    if (-not $last)  { $last  = 'lab' }

    if ($first.Length -gt 8) { $first = $first.Substring(0, 8) }
    $maxLast = [Math]::Max(1, 19 - $first.Length)
    if ($last.Length -gt $maxLast) { $last = $last.Substring(0, $maxLast) }

    $base = "$first.$last"
    if ($base.Length -gt 20) { $base = $base.Substring(0, 20) }

    $candidate = $base
    $i = 2
    while ($Seen.ContainsKey($candidate)) {
        $suffix = $i.ToString()
        $candidate = $base.Substring(0, [Math]::Min($base.Length, 20 - $suffix.Length)) + $suffix
        $i++
    }
    $Seen[$candidate] = $true
    return $candidate
}

function Get-LabCredentialRows {
    param(
        [string] $CredentialFile,
        [object] $NamePool,
        [int]    $Count,
        [string] $DomainName,
        [string] $UpnSuffix
    )

    if (-not $UpnSuffix) { $UpnSuffix = $DomainName }

    $rows = @()
    if (Test-Path $CredentialFile) {
        $csvText = Get-Content $CredentialFile | Where-Object { $_ -and $_ -notmatch '^\s*#' }
        if ($csvText) {
            $rows = @($csvText | ConvertFrom-Csv)
        }
    }

    $seenSam = @{}
    $seenName = @{}
    foreach ($row in $rows) {
        if ($row.SamAccountName) { $seenSam[$row.SamAccountName] = $true }
        if ($row.FirstName -and $row.LastName) { $seenName["$($row.FirstName).$($row.LastName)"] = $true }
    }

    while ($rows.Count -lt $Count) {
        $firstName = $NamePool.firstnames | Get-Random
        $lastName  = $NamePool.lastnames | Get-Random
        $nameKey   = "$firstName.$lastName"
        if ($seenName.ContainsKey($nameKey)) { continue }
        $seenName[$nameKey] = $true

        $sam = New-SamAccountName -FirstName $firstName -LastName $lastName -Seen $seenSam
        $rows += [PSCustomObject]@{
            FirstName      = $firstName
            LastName       = $lastName
            SamAccountName = $sam
            Password       = New-LabPassword -Prefix 'Lab'
        }
    }

    $rows = @($rows | Select-Object -First $Count)

    # UPN (Cloud/UpnSuffix) und LocalUpn (interner AD-DNS-Name) werden bei JEDEM Run aus den
    # aktuellen DomainName/UpnSuffix-Werten neu berechnet, damit die Datei nie mit einem
    # veralteten UPN stehen bleibt - siehe Get-JoinCredential fuer dasselbe Muster.
    $rows = $rows | ForEach-Object {
        [PSCustomObject]@{
            FirstName      = $_.FirstName
            LastName       = $_.LastName
            SamAccountName = $_.SamAccountName
            UPN            = "$($_.SamAccountName)@$UpnSuffix"
            LocalUpn       = "$($_.SamAccountName)@$DomainName"
            Password       = $_.Password
        }
    }

    $rows |
        ConvertTo-Csv -NoTypeInformation |
        Set-Content $CredentialFile -Encoding UTF8
    return $rows
}

function Get-JoinCredential {
    param(
        [string] $CredentialFile,
        [string] $DomainName,
        [string] $UpnSuffix
    )

    if (-not $UpnSuffix) { $UpnSuffix = $DomainName }

    # UserName/Password bleiben stabil ueber mehrere Runs (aus der bestehenden Datei
    # uebernommen); UPN und LocalUpn werden dagegen bei JEDEM Run frisch aus DomainName/
    # UpnSuffix neu geschrieben, damit die Datei nie mit einem veralteten UPN stehen bleibt
    # (z.B. wenn der UpnSuffix nachtraeglich pro Lab geaendert wird).
    $userName = 'labjoin'
    $password = $null

    if (Test-Path $CredentialFile) {
        $csvText = Get-Content $CredentialFile | Where-Object { $_ -and $_ -notmatch '^\s*#' }
        if ($csvText) {
            $existing = @($csvText | ConvertFrom-Csv)[0]
            $userName = $existing.UserName
            $password = $existing.Password
        }
    }

    if (-not $password) {
        $password = New-LabPassword -Prefix 'Join'
    }

    $row = [PSCustomObject]@{
        UserName = $userName
        UPN      = "$userName@$UpnSuffix"
        LocalUpn = "$userName@$DomainName"
        Password = $password
    }
    $row | ConvertTo-Csv -NoTypeInformation | Set-Content $CredentialFile -Encoding UTF8
    return $row
}

function Ensure-AzurePlatformRdpRule {
    param(
        [string] $SubscriptionId,
        [string] $RG,
        [string] $CustomerName
    )

    $nsgName = "nsg-$CustomerName-lab"
    $ruleState = az network nsg rule show `
        --subscription $SubscriptionId `
        --resource-group $RG `
        --nsg-name $nsgName `
        --name AllowAzurePlatformRdpInbound `
        --query provisioningState -o tsv 2>$null

    if ($LASTEXITCODE -eq 0 -and $ruleState) {
        Write-Host "[1/6] NSG Bastion/RDP-Regel vorhanden ($ruleState)." -ForegroundColor Gray
        return
    }

    Write-Host "[1/6] NSG Bastion/RDP-Regel fehlt – wird erstellt." -ForegroundColor Yellow
    az network nsg rule create `
        --subscription $SubscriptionId `
        --resource-group $RG `
        --nsg-name $nsgName `
        --name AllowAzurePlatformRdpInbound `
        --priority 900 `
        --direction Inbound `
        --access Allow `
        --protocol Tcp `
        --source-address-prefixes 168.63.129.16 `
        --source-port-ranges '*' `
        --destination-address-prefixes '*' `
        --destination-port-ranges 3389 `
        --description 'Allow Azure platform Bastion/RDP connectivity' `
        --output none
    if ($LASTEXITCODE -ne 0) {
        throw "[1/6] NSG-Regel AllowAzurePlatformRdpInbound konnte nicht erstellt werden."
    }
}

function Write-LocalValidationReport {
    param(
        [string] $Path,
        [string] $CustomerName,
        [string] $DomainName,
        [string] $ResourceGroupName,
        [string] $DcVmName,
        [string] $ClientVmName,
        [string] $DcPrivateIp,
        [string] $ClientPrivateIp,
        [string] $CredentialFile,
        [string] $JoinCredentialFile,
        [object] $LoginResult,
        [object] $DcRdpResult,
        [object] $ClientRdpResult
    )

    $content = @"
# Local Lab Validation - $CustomerName

Datum: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')

## Status

- Resource Group: $ResourceGroupName
- Domain: $DomainName
- DC VM: $DcVmName / $DcPrivateIp
- Client VM: $ClientVmName / $ClientPrivateIp
- Lokale AD-Testuser: erstellt/aktualisiert
- Client-DNS: $DcPrivateIp
- Client Domain Join: $($LoginResult.Domain)
- Testuser-Login-Pruefung: $($LoginResult.CredentialValidation)
- DC RDP Service: $($DcRdpResult.TermService), Listener: $($DcRdpResult.RdpListener)
- Client RDP Service: $($ClientRdpResult.TermService), Listener: $($ClientRdpResult.RdpListener)

## Credentials

- Testuser-Credentials: $CredentialFile
- Domain-Join-Credential: $JoinCredentialFile

Diese Dateien liegen unter `secrets/` und sind per `.gitignore` vom Commit ausgeschlossen.

## Entra-Hinweis

Entra Connect, Full Sync und Conditional Access benoetigen Entra Directory Rollen wie `Hybrid Identity Administrator` oder `Global Administrator`.
"@

    $content | Set-Content $Path -Encoding UTF8
}

function Wait-ForVmRunCommand {
    param(
        [string] $RG,
        [string] $VM,
        [string] $Label = 'VM RunCommand bereit',
        [int]    $TimeoutMinutes = 30
    )

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $failedProbes = 0
    $reapplyTried = $false
    $restartTried = $false
    while ($sw.Elapsed.TotalMinutes -lt $TimeoutMinutes) {
        $elapsed = $sw.Elapsed.ToString('mm\:ss')
        try {
            $instanceViewText = Invoke-AzCliWithTimeout -TimeoutSeconds 60 -Arguments @(
                'vm', 'get-instance-view',
                '--resource-group', $RG,
                '--name', $VM,
                '--output', 'json'
            )
            $instanceView = $instanceViewText | ConvertFrom-Json
            $powerState = @($instanceView.instanceView.statuses | Where-Object { $_.code -like 'PowerState/*' } | Select-Object -First 1).code
            $agentStatus = $instanceView.instanceView.vmAgent.statuses[0].displayStatus
            $agentMessage = $instanceView.instanceView.vmAgent.statuses[0].message
        }
        catch {
            $powerState = 'unbekannt'
            $agentStatus = 'unbekannt'
            $agentMessage = "InstanceView nicht lesbar: $($_.Exception.Message)"
        }

        if ($powerState -eq 'PowerState/running') {
            try {
                $msg = Invoke-AzVmCmd -RG $RG -VM $VM -Script 'Write-Output "__RUNCOMMAND_READY__"' -TimeoutSeconds 90
                if ($msg -match 'READY') {
                    Write-Status "$Label - bereit nach $elapsed" Green
                    return
                }

                Write-Status "$Label - RunCommand antwortet ohne READY-Sentinel, wird aber als bereit gewertet. Antwort: $(Get-TextPreview $msg 3)" Yellow
                return
            } catch {
                $failedProbes++
                Write-Status "$Label - RunCommand-Probe $failedProbes fehlgeschlagen: $($_.Exception.Message)" Yellow

                if (-not $reapplyTried -and $failedProbes -ge 2) {
                    Repair-AzVmRunCommand -RG $RG -VM $VM -Reason "$Label seit $elapsed nicht per RunCommand erreichbar"
                    $reapplyTried = $true
                    continue
                }

                if (-not $restartTried -and $failedProbes -ge 4) {
                    Restart-AzVmAndWait -RG $RG -VM $VM -Reason "$Label seit $elapsed nicht per RunCommand erreichbar"
                    $restartTried = $true
                    $failedProbes = 0
                    continue
                }
            }
        }

        if (-not $powerState) { $powerState = 'unbekannt' }
        if (-not $agentStatus) { $agentStatus = 'unbekannt' }
        if ($agentMessage) {
            Write-Status "$Label - warte seit $elapsed (PowerState: $powerState, Agent: $agentStatus - $agentMessage)"
        }
        else {
            Write-Status "$Label - warte seit $elapsed (PowerState: $powerState, Agent: $agentStatus)"
        }
        Start-Sleep -Seconds 30
    }

    throw "$Label - Timeout nach $TimeoutMinutes Minuten. VM laeuft, aber Azure RunCommand/VM-Agent wurde nicht bereit. Portal-Stop/Start oder Agent-Reparatur pruefen."
}

function Wait-ForDomainReady {
    param(
        [string] $RG,
        [string] $VM,
        [int]    $TimeoutMinutes = 30
    )

    $checkScript = 'try { Import-Module ActiveDirectory -ErrorAction Stop; $d = Get-ADDomain -ErrorAction Stop; $adws = Get-Service ADWS -ErrorAction Stop; if ($adws.Status -eq "Running") { "READY:$($d.DNSRoot)" } else { "WAIT:ADWS=$($adws.Status)" } } catch { "WAIT:$($_.Exception.Message)" }'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalMinutes -lt $TimeoutMinutes) {
        $elapsed = $sw.Elapsed.ToString('mm\:ss')
        try {
            $msg = Invoke-AzVmCmd -RG $RG -VM $VM -Script $checkScript
            if ($msg -match 'READY:') {
                Write-Status "AD DS bereit nach $elapsed ($msg)" Green
                return
            }
            Write-Status "AD DS noch nicht bereit seit $elapsed - $msg"
        } catch {
            Write-Status "AD DS Check wartet seit $elapsed - RunCommand noch nicht stabil"
        }
        Start-Sleep -Seconds 30
    }

    throw "AD DS wurde nach $TimeoutMinutes Minuten nicht bereit."
}

function Wait-ForEntraConnectConfiguration {
    param(
        [string] $RG,
        [string] $VM,
        [string] $DomainNetbios,
        [int]    $TimeoutMinutes = 120
    )

    $stateScript = 'if(Get-Service ADSync -EA SilentlyContinue){"SERVICE=YES"}elseif(Get-ItemProperty HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*,HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\* -EA SilentlyContinue | Where-Object {$_.DisplayName -like "Microsoft Entra Connect Sync*" -or $_.DisplayName -like "Microsoft Azure AD Connect*"}){"PRODUCT=YES_SERVICE=NO"}else{"PRODUCT=NO"}'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()

    while ($sw.Elapsed.TotalMinutes -lt $TimeoutMinutes) {
        try {
            $state = Invoke-AzVmCmd -RG $RG -VM $VM -Script $stateScript
        } catch {
            Write-Status "[4d/4d] ADSync-Check wartet seit $($sw.Elapsed.ToString('mm\:ss')) - RunCommand noch nicht stabil"
            Start-Sleep -Seconds 30
            continue
        }

        if ($state -match 'SERVICE=YES') {
            Write-Status "[4d/4d] ADSync-Dienst gefunden nach $($sw.Elapsed.ToString('mm\:ss'))" Green
            return
        }
        if ($state -match 'PRODUCT=NO') {
            throw "[4d/4d] Entra Connect Produkt wurde nicht gefunden. Wizard kann nicht gestartet werden."
        }

        Write-Host ""
        Write-Host "[4d/4d] Entra Connect ist installiert, aber noch nicht konfiguriert." -ForegroundColor Yellow
        Write-Host "        ADSync-Dienst fehlt ($state). [5/6] bleibt gesperrt, bis der Wizard fertig ist."
        Write-Host ""
        Write-Host "        Auf der VM '$VM':"
        Write-Host "        1. Azure Portal > $RG > $VM > Connect / Bastion oder RDP/JIT"
        Write-Host "        2. Starte: C:\Program Files\Microsoft Azure Active Directory Connect\AzureADConnect.exe"
        Write-Host "        3. Express settings verwenden"
        Write-Host "        4. Microsoft Entra: Konto mit Rolle Hybrid Identity Administrator verwenden"
        Write-Host "        5. AD DS: $DomainNetbios\labadmin mit dem VM/Admin-Passwort verwenden"
        Write-Host "        6. Wizard bis Configure/Fertigstellen abschliessen"
        Write-Host "        7. Danach hier Enter druecken oder W zum Warten nutzen"
        Write-Host ""

        $answer = Read-Host "Enter = erneut pruefen, W = 60s warten, A = abbrechen"
        if ($answer -match '^[aA]$') {
            throw "[4d/4d] Entra-Connect-Konfiguration vom Benutzer abgebrochen."
        }
        if ($answer -match '^[wW]$') {
            Write-Status "[4d/4d] Warte 60 Sekunden auf manuelle Konfiguration ..."
            Start-Sleep -Seconds 60
        }
    }

    throw "[4d/4d] ADSync wurde nach $TimeoutMinutes Minuten nicht gefunden."
}

function Test-NoForeignHybridSync {
    param(
        [Parameter(Mandatory)] [string] $DomainName
    )

    Write-Status "[4/0] Preflight: pruefe Tenant auf bestehende Hybrid-Identity-Konfiguration aus anderer Domain ..."
    $dcSuffix = 'DC=' + ($DomainName -split '\.' -join ',DC=')

    $orgJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/organization?`$select=onPremisesSyncEnabled,onPremisesLastSyncDateTime" -o json
    if ($LASTEXITCODE -ne 0) {
        throw "[4/0] Tenant-Organisationsdaten konnten nicht gelesen werden (az rest ExitCode $LASTEXITCODE). Ohne diese Pruefung wird [4/6] nicht gestartet."
    }
    $org = (($orgJson | ConvertFrom-Json).value | Select-Object -First 1)

    $syncedUsersJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/users?`$filter=onPremisesSyncEnabled eq true&`$select=onPremisesDistinguishedName" -o json
    if ($LASTEXITCODE -ne 0) {
        throw "[4/0] Bestehende synced User im Tenant konnten nicht gelesen werden (az rest ExitCode $LASTEXITCODE). Ohne diese Pruefung wird [4/6] nicht gestartet."
    }
    $syncedUsers = @(($syncedUsersJson | ConvertFrom-Json).value)
    $foreignSyncedUsers = @($syncedUsers | Where-Object { $_.onPremisesDistinguishedName -and $_.onPremisesDistinguishedName -notlike "*$dcSuffix" })

    if ($foreignSyncedUsers.Count -gt 0) {
        $foreignDomains = @($foreignSyncedUsers | ForEach-Object {
            $dcParts = [regex]::Matches($_.onPremisesDistinguishedName, 'DC=([^,]+)') | ForEach-Object { $_.Groups[1].Value }
            if ($dcParts) { $dcParts -join '.' }
        } | Sort-Object -Unique)

        Write-Host ""
        Write-Host "[4/0] Achtung: Im Tenant existieren bereits $($foreignSyncedUsers.Count) synced User aus einer ANDEREN AD-Domain (nicht '$dcSuffix')." -ForegroundColor Yellow
        Write-Host "        Gefundene Fremd-Domain(s): $($foreignDomains -join ', ')" -ForegroundColor Yellow
        Write-Host "        Das kann eine bestehende, vermutlich produktive Hybrid-Identity-/Entra-Connect-Konfiguration sein -" -ForegroundColor Yellow
        Write-Host "        ein zweiter Entra-Connect-Server aus diesem Lab koennte diese gefaehrden (Sync-Konflikt, moegliche Deaktivierung des bestehenden Connectors)." -ForegroundColor Yellow
        Write-Host "        Es kann aber auch harmloser Restmuell aus frueheren Lab-Laeufen in diesem Tenant sein (z.B. Playground)." -ForegroundColor Yellow
        Write-Host ""
        $answer = Read-Host "Trotzdem fortfahren? Nur 'y' fortfahren, alles andere bricht ab"
        if ($answer -notmatch '^[yY]$') {
            throw "[4/0] Abbruch durch Benutzer (Fremd-Domain(s) im Tenant gefunden: $($foreignDomains -join ', '))."
        }
        Write-Status "[4/0] Fortfahren trotz Fremd-Domain(s) $($foreignDomains -join ', ') - vom Benutzer bestaetigt." Yellow
    }

    if ($org.onPremisesSyncEnabled) {
        Write-Status "[4/0] Achtung: Tenant meldet onPremisesSyncEnabled=true, aber keine synced User aus fremder Domain gefunden (LastSync: $($org.onPremisesLastSyncDateTime)). Ungewoehnlicher Zwischenzustand - manuell im Entra Admin Center pruefen, bevor fortgefahren wird." Yellow
    }

    Write-Status "[4/0] Preflight ok - kein Hinweis auf bestehende Hybrid-Konfiguration aus einer anderen Domain." Green
}

function Get-AdSyncModuleBootstrap {
    return @'
$moduleCandidates = @(
    'ADSync',
    'C:\Program Files\Microsoft Azure AD Sync\Bin\ADSync\ADSync.psd1',
    'C:\Program Files\Microsoft Azure AD Sync\Bin\ADSync\ADSync.psm1',
    'C:\Program Files\Microsoft Azure AD Connect\ADSync\ADSync.psd1',
    'C:\Program Files\Microsoft Azure Active Directory Connect\ADSync\ADSync.psd1'
)

$moduleLoaded = $false
foreach ($moduleCandidate in $moduleCandidates) {
    try {
        if ($moduleCandidate -eq 'ADSync' -or (Test-Path $moduleCandidate)) {
            Import-Module $moduleCandidate -ErrorAction Stop
            $moduleLoaded = $true
            break
        }
    } catch {
        # Continue with explicit installation paths below.
    }
}

if (-not $moduleLoaded) {
    throw "ADSync-Modul nicht gefunden. Gepruefte Pfade: $($moduleCandidates -join ', ')"
}
'@
}

Write-Host ""
Write-Host "╔══════════════════════════════════════════╗" -ForegroundColor Cyan
Write-Host "║   Hybrid Identity Lab – Deployment       ║" -ForegroundColor Cyan
Write-Host "╚══════════════════════════════════════════╝" -ForegroundColor Cyan
Write-Host ""

if (-not $TenantId)       { $TenantId       = Read-Host "Tenant ID" }
if (-not $SubscriptionId) { $SubscriptionId = Read-Host "Subscription ID" }

if (-not $ParametersFile) {
    $generatedPath = Join-Path $PSScriptRoot 'bicep/parameters/generated'
    $examplesPath  = Join-Path $PSScriptRoot 'bicep/parameters/examples'

    $files = @()
    if (Test-Path $generatedPath) {
        $files = @(Get-ChildItem $generatedPath -Filter "*.json" | Sort-Object LastWriteTime -Descending)
    }

    if ($files.Count -eq 0 -and (Test-Path $examplesPath)) {
        $files = @(Get-ChildItem $examplesPath -Filter "*.json" | Sort-Object Name)
        if ($files.Count -gt 0) {
            Write-Host "Keine generierte Parameterdatei gefunden - verwende Beispielparameter." -ForegroundColor Yellow
        }
    }

    if ($files.Count -eq 0) {
        Write-Error "Keine Parameterdatei gefunden. Erstelle eine Datei aus bicep/parameters/template.json oder nutze bicep/parameters/examples/*.json."
        exit 1
    }
    $ParametersFile = $files[0].FullName
    Write-Host "Verwende: $($files[0].Name)" -ForegroundColor Cyan
}

az account set --subscription $SubscriptionId 2>$null
if ($LASTEXITCODE -ne 0) { Write-Error "az login --tenant $TenantId fehlt."; exit 1 }

$params            = Get-Content $ParametersFile | ConvertFrom-Json
$customerName      = $params.parameters.customerName.value
$domainName        = $params.parameters.domainName.value
$domainNetbios     = $params.parameters.domainNetbios.value
$adminUsername     = if ($params.parameters.adminUsername.value) { $params.parameters.adminUsername.value } else { 'labadmin' }
# Optional: echte, verifizierte Cloud-Domain fuer die Testuser-UPNs, falls sie vom internen
# AD-DNS-Namen (domainName) abweicht. Wird als zusaetzlicher UPN-Suffix am Forest registriert.
$upnSuffix         = if ($params.parameters.upnSuffix.value) { $params.parameters.upnSuffix.value } else { $domainName }

# Optional: Tenant, in den Entra Connect tatsaechlich synct, falls er vom ARM-Tenant
# ($TenantId, Besitzer der Azure-Subscription) abweicht (z.B. Playground statt Kunde).
# Faellt auf $TenantId zurueck, wenn nicht gesetzt - dann sind ARM- und Sync-Tenant identisch
# und es aendert sich nichts am bisherigen Verhalten.
$entraTenantId     = if ($params.parameters.entraTenantId.value) { $params.parameters.entraTenantId.value } else { $TenantId }

# Optional: kleinere/guenstigere Ziel-VM-Groesse fuer den Dauerbetrieb nach dem Setup.
# vmSizeDc/vmSizeClient (Bicep-Parameter) bleiben die Install-Groesse - waehrend Forest-
# Promotion und Entra-Connect-Installation braucht es konstante, nicht gedrosselte CPU-
# Leistung. Fallback: wenn kein *Final-Wert gesetzt ist, bleibt die Groesse unveraendert.
$vmSizeDcFinal     = if ($params.parameters.vmSizeDcFinal.value) { $params.parameters.vmSizeDcFinal.value } else { $params.parameters.vmSizeDc.value }
$vmSizeClientFinal = if ($params.parameters.vmSizeClientFinal.value) { $params.parameters.vmSizeClientFinal.value } else { $params.parameters.vmSizeClient.value }

# Landing-Zone-Modus: vorhandenes VNet + eigene Namenskonvention statt isoliertem Lab-Netz.
# Wenn die Parameterdatei diese Felder nicht hat (aeltere/Playground-Dateien), gilt weiterhin
# das bisherige Verhalten (eigenes VNet, rg-hybrid-lab-<customerName>-Namensschema).
$useExistingNetwork = [bool]($params.parameters.useExistingNetwork.value)
$resourceGroupName  = if ($params.parameters.resourceGroupNameOverride.value) { $params.parameters.resourceGroupNameOverride.value } else { "rg-hybrid-lab-$customerName" }
$dcVmName           = if ($params.parameters.dcVmNameOverride.value) { $params.parameters.dcVmNameOverride.value } else { "vm-dc-$customerName" }
$clientVmName       = if ($params.parameters.clientVmNameOverride.value) { $params.parameters.clientVmNameOverride.value } else { "vm-client-$customerName" }

$subscriptionName = az account show --query name -o tsv 2>$null

Write-Host ""
Write-Host "Folgendes Lab wird jetzt deployt:" -ForegroundColor Yellow
Write-Host "  Tenant ID:      $TenantId"
Write-Host "  Subscription:   $subscriptionName ($SubscriptionId)"
Write-Host "  Kunde:          $customerName"
Write-Host "  Domain:         $domainName"
Write-Host "  Resource Group: $resourceGroupName"
Write-Host ""
$confirmName = Read-Host "Zum Fortfahren exakten Kundennamen eintippen ('$customerName')"
if ($confirmName -ne $customerName) {
    Write-Error "Kundenname stimmt nicht ueberein ('$confirmName' vs. '$customerName') - Deployment wird abgebrochen."
    exit 1
}
Write-Host ""

# ── [1/6] Bicep ───────────────────────────────────────────────────────────────
$rgState = az group show --name $resourceGroupName --query properties.provisioningState -o tsv 2>$null
$dcVmExists     = az vm show --resource-group $resourceGroupName --name $dcVmName --query name -o tsv 2>$null
$clientVmExists = az vm show --resource-group $resourceGroupName --name $clientVmName --query name -o tsv 2>$null
if ($rgState -eq 'Succeeded' -and $dcVmExists -eq $dcVmName -and $clientVmExists -eq $clientVmName) {
    Write-Host "[1/6] Infrastruktur bereits vorhanden – wird uebersprungen." -ForegroundColor Gray
} else {
    if ($rgState -eq 'Succeeded') {
        Write-Host "[1/6] Resource Group existiert, aber Infrastruktur ist unvollstaendig – Bicep wird erneut ausgefuehrt." -ForegroundColor Yellow
    }
    if (-not $AdminPassword) { $AdminPassword = Read-Host "VM Admin-Passwort" -AsSecureString }
    $adminPwd = [System.Net.NetworkCredential]::new('', $AdminPassword).Password

    Step-Start "[1/6] Bicep deployen (VNet, NSG, VMs) ..."
    $deploymentName = "hybrid-lab-$customerName"

    # Password sicher als ARM-JSON (verhindert Shell-Escaping-Probleme)
    $tmpPwd = [System.IO.Path]::GetTempFileName() + ".json"
    [ordered]@{ parameters = [ordered]@{ adminPassword = [ordered]@{ value = $adminPwd } } } |
        ConvertTo-Json | Set-Content $tmpPwd -Encoding UTF8

    $tmpOut = [System.IO.Path]::GetTempFileName()
    $tmpErr = [System.IO.Path]::GetTempFileName()
    try {
        $azArgs = @(
            'deployment', 'sub', 'create',
            '--location', 'westeurope',
            '--template-file', "$PSScriptRoot/bicep/main.bicep",
            '--parameters', $ParametersFile,
            '--parameters', $tmpPwd,
            '--name', $deploymentName,
            '--output', 'json'
        )
        $deployProc = Start-Process -FilePath 'az' -ArgumentList $azArgs `
            -NoNewWindow -PassThru `
            -RedirectStandardOutput $tmpOut `
            -RedirectStandardError $tmpErr

        $deploySw = [System.Diagnostics.Stopwatch]::StartNew()
        while (-not $deployProc.WaitForExit(20000)) {
            $state = az deployment sub show --name $deploymentName --query properties.provisioningState -o tsv 2>$null
            if (-not $state) { $state = 'Initialisierung' }
            Write-Status "[1/6] Bicep laeuft seit $($deploySw.Elapsed.ToString('mm\:ss')) - Azure: $state"
        }

        $deployProc.WaitForExit()
        $deployExitCode = $deployProc.ExitCode
        $deployProc.Dispose()
        $deployOut = Get-Content $tmpOut -Raw -ErrorAction SilentlyContinue
        $deployErr = Get-Content $tmpErr -Raw -ErrorAction SilentlyContinue
    } finally {
        Remove-Item $tmpPwd, $tmpOut, $tmpErr -Force -ErrorAction SilentlyContinue
    }

    $deployOutput = ($deployOut -join [Environment]::NewLine)

    if ($deployExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($deployOutput)) {
        $err = az deployment sub show --name $deploymentName --query properties.error -o json 2>$null
        $errText = ($err -join [Environment]::NewLine)
        Write-Error "[1/6] Bicep fehlgeschlagen (ExitCode $deployExitCode).`nAzure CLI stderr:`n$(Get-TextPreview $deployErr)`nDeployment error:`n$(Get-TextPreview $errText)`nStdout:`n$(Get-TextPreview $deployOutput)"
        exit 1
    }

    $parseError = $null
    $deployResult = try { $deployOutput | ConvertFrom-Json -ErrorAction Stop } catch { $parseError = $_; $null }
    if (-not $deployResult) {
        Write-Error "[1/6] Bicep-Output konnte nicht geparsed werden: $($parseError.Exception.Message)`nStdout-Anfang:`n$(Get-TextPreview $deployOutput)`nStderr-Anfang:`n$(Get-TextPreview $deployErr)"
        exit 1
    }
    if (-not $deployResult.properties.outputs) {
        Write-Error "[1/6] Bicep lieferte keine Outputs. Pruefe das Portal.`nStdout-Anfang:`n$(Get-TextPreview $deployOutput)`nStderr-Anfang:`n$(Get-TextPreview $deployErr)"
        exit 1
    }
    $dcVmName       = $deployResult.properties.outputs.dcVmName.value
    $clientVmName   = $deployResult.properties.outputs.clientVmName.value
    $dcPrivateIp    = $deployResult.properties.outputs.dcPrivateIp.value
    $clientPrivateIp = $deployResult.properties.outputs.clientPrivateIp.value
    Step-Done "[1/6] ✓ Infrastruktur erstellt: DC=$dcVmName"
}

if (-not $dcPrivateIp) {
    # [1/6] wurde uebersprungen (Infrastruktur existierte schon) - IP live ueber die tatsaechlich
    # an der VM haengende NIC lesen (nicht ueber einen angenommenen NIC-Namen), damit das
    # unabhaengig vom verwendeten Namensschema (Playground vs. sae-weu-Landing-Zone) funktioniert.
    $dcNicId     = az vm show --resource-group $resourceGroupName --name $dcVmName --query "networkProfile.networkInterfaces[0].id" -o tsv 2>$null
    $clientNicId = az vm show --resource-group $resourceGroupName --name $clientVmName --query "networkProfile.networkInterfaces[0].id" -o tsv 2>$null
    if ($dcNicId) { $dcPrivateIp = az network nic show --ids $dcNicId --query "ipConfigurations[0].privateIPAddress" -o tsv 2>$null }
    if ($clientNicId) { $clientPrivateIp = az network nic show --ids $clientNicId --query "ipConfigurations[0].privateIPAddress" -o tsv 2>$null }
}

$rg = $resourceGroupName
$vm = $dcVmName

if ($useExistingNetwork) {
    Write-Host "[1/6] useExistingNetwork aktiv - eigene Lab-NSG/RDP-Regel wird uebersprungen (Landing-Zone verwaltet das Netzwerk selbst)." -ForegroundColor Gray
} else {
    Ensure-AzurePlatformRdpRule -SubscriptionId $SubscriptionId -RG $rg -CustomerName $customerName
}

# ── [2/6] Domain Controller ───────────────────────────────────────────────────
Wait-ForVmRunCommand -RG $rg -VM $vm -Label "[2/6] DC VM RunCommand"
$dcStateScript = 'try { $feature = (Get-WindowsFeature AD-Domain-Services).InstallState; Import-Module ActiveDirectory -ErrorAction Stop; $d = Get-ADDomain -ErrorAction Stop; $adws = Get-Service ADWS -ErrorAction Stop; if ($adws.Status -eq "Running") { "DOMAIN_READY:$($d.DNSRoot)" } else { "DOMAIN_WAIT:ADWS=$($adws.Status)" } } catch { if ($feature -eq "Installed") { "FEATURE_ONLY:$($_.Exception.Message)" } else { "NOT_INSTALLED:$feature" } }'
$dcState = Invoke-AzVmCmd -RG $rg -VM $vm -Script $dcStateScript -TimeoutSeconds 180
if ($dcState -match '^DOMAIN_READY:' -or $dcState -match '^DOMAIN_WAIT:') {
    Write-Host "[2/6] DC bereits konfiguriert – uebersprungen. ($dcState)" -ForegroundColor Gray
    Wait-ForDomainReady -RG $rg -VM $vm -TimeoutMinutes 20
} else {
    if (-not $SafeModePassword) { $SafeModePassword = Read-Host "DSRM Safe-Mode Passwort" -AsSecureString }
    $safePwd = [System.Net.NetworkCredential]::new('', $SafeModePassword).Password

    if ($dcState -match '^FEATURE_ONLY:') {
        Write-Host "[2a/2] AD DS Feature bereits installiert – Promotion wird fortgesetzt." -ForegroundColor Gray
    } else {
        Step-Start "[2a/2] AD DS Feature installieren ..."
        Invoke-AzVmRun -RG $rg -VM $vm -Script 'Install-WindowsFeature -Name AD-Domain-Services,DNS -IncludeManagementTools' -TimeoutSeconds 1200
        Step-Done "[2a/2] ✓ AD DS installiert"
    }

    Step-Start "[2b/2] Domain erstellen + DC promoten (VM startet danach neu) ..."
    $promoteCmd = "Import-Module ADDSDeployment; Install-ADDSForest" +
        " -DomainName '$domainName' -DomainNetbiosName '$domainNetbios'" +
        " -ForestMode 'Win2012R2' -DomainMode 'Win2012R2'" +
        " -SafeModeAdministratorPassword (ConvertTo-SecureString '$safePwd' -AsPlainText -Force)" +
        " -InstallDns -Force -NoRebootOnCompletion:`$false"
    Invoke-AzVmRun -RG $rg -VM $vm -Script $promoteCmd -TimeoutSeconds 1800
    Step-Done "[2b/2] ✓ DC konfiguriert"

    Write-Host "    VM startet neu – warte auf echte Bereitschaft..." -ForegroundColor Gray
    Wait-ForVmRunCommand -RG $rg -VM $vm -Label "[2b/2] DC VM nach Neustart" -TimeoutMinutes 30
    Wait-ForDomainReady -RG $rg -VM $vm -TimeoutMinutes 30
}

# ── [3/6] Lokales AD + Client-Test ────────────────────────────────────────────
$count = [int]$params.parameters.testUserCount.value
$secretDir = Join-Path $PSScriptRoot 'secrets'
$reportDir = Join-Path $PSScriptRoot 'reports/generated'
New-Item -ItemType Directory -Path $secretDir, $reportDir -Force | Out-Null

$credentialFile = Join-Path $secretDir "$customerName-local-ad-testusers.credential"
$joinCredentialFile = Join-Path $secretDir "$customerName-domain-join.credential"
$localReportFile = Join-Path $reportDir "$(Get-Date -Format 'yyyy-MM-dd')-$customerName-local-validation.md"

Step-Start "[3a/3] Lokale AD-Testuser sicherstellen ..."
$pool = Get-Content "$PSScriptRoot/data/usernames.json" | ConvertFrom-Json
$credentialRows = @(Get-LabCredentialRows -CredentialFile $credentialFile -NamePool $pool -Count $count -DomainName $domainName -UpnSuffix $upnSuffix)
$users = $credentialRows | ForEach-Object {
    [PSCustomObject]@{
        FirstName      = $_.FirstName
        LastName       = $_.LastName
        SamAccountName = $_.SamAccountName
        Password       = $_.Password
    }
}
$usersJson = $users | ConvertTo-Json -Compress
$ensureUsersResult = Invoke-AzVmScriptFile `
    -RG $rg `
    -VM $vm `
    -Path "$PSScriptRoot/scripts/06-ensure-local-ad-testusers.ps1" `
    -Parameters @("DomainName=$domainName", "UsersJson=$usersJson", "UpnSuffix=$upnSuffix", "AdminUserName=$adminUsername") `
    -TimeoutSeconds 900
$labUserCountScript = 'Import-Module ActiveDirectory; $domainDn = (Get-ADDomain).DistinguishedName; $ou = "OU=LabUsers,$domainDn"; (Get-ADUser -SearchBase $ou -Filter * | Measure-Object).Count'
$userCount = [int]((Invoke-AzVmCmd -RG $rg -VM $vm -Script $labUserCountScript) -replace '\D','')
if ($userCount -lt $count) {
    throw "[3a/3] Erwartet: $count Lab-Testuser, gefunden: $userCount. Ergebnis: $ensureUsersResult"
}
Step-Done "[3a/3] ✓ $userCount lokale AD-Testuser bereit"

Step-Start "[3b/3] Client DNS setzen + Domain Join ..."
$joinCredential = Get-JoinCredential -CredentialFile $joinCredentialFile -DomainName $domainName -UpnSuffix $upnSuffix
$joinAccountResult = Invoke-AzVmScriptFile `
    -RG $rg `
    -VM $vm `
    -Path "$PSScriptRoot/scripts/07-ensure-domain-join-account.ps1" `
    -Parameters @("UserName=$($joinCredential.UserName)", "Password=$($joinCredential.Password)", "UpnSuffix=$upnSuffix") `
    -TimeoutSeconds 600
Write-Status "[3b/3] Domain-Join-Konto bereit: $(Get-TextPreview $joinAccountResult 3)"

Wait-ForVmRunCommand -RG $rg -VM $clientVmName -Label "[3b/3] Client VM RunCommand" -TimeoutMinutes 20
$clientJoinResultText = Invoke-AzVmScriptFile `
    -RG $rg `
    -VM $clientVmName `
    -Path "$PSScriptRoot/scripts/08-configure-client-domain.ps1" `
    -Parameters @(
        "DomainName=$domainName",
        "DomainNetbios=$domainNetbios",
        "DcIp=$dcPrivateIp",
        "JoinUserName=$($joinCredential.UserName)",
        "JoinPassword=$($joinCredential.Password)"
    ) `
    -TimeoutSeconds 900
$clientJoinResult = ConvertFrom-RunCommandJson -Text $clientJoinResultText -Label '[3b/3] Client Domain Join Ergebnis'
if ($clientJoinResult.Status -eq 'JoinedPendingRestart') {
    Write-Host "    Client wurde der Domain hinzugefuegt – Neustart wird ausgefuehrt." -ForegroundColor Gray
    az vm restart --resource-group $rg --name $clientVmName --no-wait 2>$null
    if ($LASTEXITCODE -ne 0) {
        throw "[3b/3] Client-Neustart nach Domain Join konnte nicht gestartet werden."
    }
    Wait-ForVmRunCommand -RG $rg -VM $clientVmName -Label "[3b/3] Client VM nach Domain Join" -TimeoutMinutes 30
}
Step-Done "[3b/3] ✓ Client DNS/Domain Join bereit ($($clientJoinResult.Status))"

Step-Start "[3c/3] Lokalen Login + RDP-Bereitschaft pruefen ..."
$testUser = $credentialRows[0]
$loginResultText = Invoke-AzVmScriptFile `
    -RG $rg `
    -VM $clientVmName `
    -Path "$PSScriptRoot/scripts/09-test-client-domain-login.ps1" `
    -Parameters @(
        "DomainName=$domainName",
        "TestUserSam=$($testUser.SamAccountName)",
        "TestUserPassword=$($testUser.Password)",
        "DcIp=$dcPrivateIp"
    ) `
    -TimeoutSeconds 600
$loginResult = ConvertFrom-RunCommandJson -Text $loginResultText -Label '[3c/3] Login-Test Ergebnis'

$rdpReadinessScript = '$svc=Get-Service TermService; $listener=[bool](Get-NetTCPConnection -LocalPort 3389 -State Listen -EA SilentlyContinue); [pscustomobject]@{ComputerName=$env:COMPUTERNAME;TermService=$svc.Status.ToString();RdpListener=$listener}|ConvertTo-Json'
$dcRdpResult = ConvertFrom-RunCommandJson -Text (Invoke-AzVmCmd -RG $rg -VM $vm -Script $rdpReadinessScript) -Label '[3c/3] DC RDP Ergebnis'
$clientRdpResult = ConvertFrom-RunCommandJson -Text (Invoke-AzVmCmd -RG $rg -VM $clientVmName -Script $rdpReadinessScript) -Label '[3c/3] Client RDP Ergebnis'

Write-LocalValidationReport `
    -Path $localReportFile `
    -CustomerName $customerName `
    -DomainName $domainName `
    -ResourceGroupName $resourceGroupName `
    -DcVmName $dcVmName `
    -ClientVmName $clientVmName `
    -DcPrivateIp $dcPrivateIp `
    -ClientPrivateIp $clientPrivateIp `
    -CredentialFile $credentialFile `
    -JoinCredentialFile $joinCredentialFile `
    -LoginResult $loginResult `
    -DcRdpResult $dcRdpResult `
    -ClientRdpResult $clientRdpResult
Step-Done "[3c/3] ✓ Login/RDP geprueft, Report: $localReportFile"

if ($SkipEntraConnect) {
    Write-Host "[4/6] Entra Connect wird wegen -SkipEntraConnect uebersprungen." -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Lokaler Lab-Teil abgeschlossen:"
    Write-Host "  Domain:       $domainName"
    Write-Host "  Testuser:     $credentialFile"
    Write-Host "  Report:       $localReportFile"
    Write-Host "  Client Login: $($loginResult.TestedUser)"
    Write-Host ""
    return
}

if ($entraTenantId -eq $TenantId) {
    Test-NoForeignHybridSync -DomainName $domainName
}
else {
    Write-Status "[4/0] Preflight uebersprungen - Entra-Sync-Ziel-Tenant ($entraTenantId) weicht vom ARM-Tenant ($TenantId) ab; die aktuelle az-Session steckt noch im ARM-Tenant, eine Pruefung hier wuerde also den falschen Tenant abfragen." Yellow
}

# ── [4/6] Entra Connect ───────────────────────────────────────────────────────
$aadcStateScript = 'if(Get-Service ADSync -EA SilentlyContinue){"SERVICE=YES"}elseif(Get-ItemProperty HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*,HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\* -EA SilentlyContinue | Where-Object {$_.DisplayName -like "Microsoft Entra Connect Sync*" -or $_.DisplayName -like "Microsoft Azure AD Connect*"}){"PRODUCT=YES_SERVICE=NO"}else{"PRODUCT=NO"}'
$svcState = Invoke-AzVmCmd -RG $rg -VM $vm -Script $aadcStateScript
if ($svcState -match 'SERVICE=YES') {
    Write-Host "[4/6] Entra Connect bereits installiert – uebersprungen." -ForegroundColor Gray
} elseif ($svcState -match 'PRODUCT=YES_SERVICE=NO') {
    Wait-ForEntraConnectConfiguration -RG $rg -VM $vm -DomainNetbios $domainNetbios
} else {
    $msiPath = 'C:\Temp\AzureADConnect.msi'
    $msiUrl  = 'https://download.microsoft.com/download/B/0/0/B00291D0-5A83-4DE7-86F5-980BC00DE05A/AzureADConnect.msi'
    $msiLog  = 'C:\Temp\AzureADConnect-install.log'

    $msiExists = Invoke-AzVmCmd -RG $rg -VM $vm -Script "if(Test-Path '$msiPath'){'YES'}else{'NO'}"
    if ($msiExists -match 'YES') {
        Write-Host "[4a/4d] MSI bereits vorhanden – Download uebersprungen." -ForegroundColor Gray
    } else {
        Write-Host "[4a/4d] Entra Connect herunterladen (~1.2 GB via BITS) ..." -ForegroundColor Yellow

        # BITS-Job starten (kehrt sofort zurueck)
        try {
            Invoke-AzVmRun -RG $rg -VM $vm -TimeoutSeconds 180 -Script "New-Item -ItemType Directory C:\Temp -Force | Out-Null; Start-BitsTransfer -Source '$msiUrl' -Destination '$msiPath' -Asynchronous -DisplayName 'LabDownload'"
        }
        catch {
            throw "[4a/4d] BITS-Download konnte auf '$vm' nicht gestartet werden. $($_.Exception.Message)"
        }

        # Fortschritt pollen
        $downloadSw = [System.Diagnostics.Stopwatch]::StartNew()
        while ($true) {
            $info = Invoke-AzVmCmd -RG $rg -VM $vm -Script '$j=Get-BitsTransfer -Name "LabDownload" -EA SilentlyContinue; if($j){"$($j.BytesTransferred)/$($j.BytesTotal)/$($j.JobState)"}else{"DONE/1/Transferred"}'
            $parts = $info -split '/'
            if ($parts.Count -lt 3) {
                Write-Status "[4a/4d] Download-Status noch unklar seit $($downloadSw.Elapsed.ToString('mm\:ss')) - $info"
                Start-Sleep -Seconds 15
                continue
            }
            if ($parts[2] -match 'Transferred') {
                if ($parts[0] -ne 'DONE') {
                    Invoke-AzVmRun -RG $rg -VM $vm -TimeoutSeconds 180 -Script 'Get-BitsTransfer -Name "LabDownload" -EA SilentlyContinue | Complete-BitsTransfer'
                }
                break
            }
            $mb  = [math]::Round([long]$parts[0]/1MB)
            $tot = if ([long]$parts[1] -gt 0) { [math]::Round([long]$parts[1]/1MB) } else { 1200 }
            $pct = [math]::Min(99, [math]::Round($mb/$tot*100))
            Write-Status "[4a/4d] Download seit $($downloadSw.Elapsed.ToString('mm\:ss')) - $mb MB / $tot MB ($pct%) - $($parts[2])"
        }
        Write-Host "[4a/4d] ✓ Download abgeschlossen." -ForegroundColor Green
    }

    Step-Start "[4b/4d] Entra Connect installieren ..."
    $installScript = "`$args = @('/i', '$msiPath', '/quiet', '/norestart', '/L*v', '$msiLog'); `$p = Start-Process -FilePath 'msiexec.exe' -ArgumentList `$args -Wait -PassThru; `"EXITCODE=`$(`$p.ExitCode)`"; if (Test-Path 'C:\Program Files\Microsoft Azure Active Directory Connect') { 'BIN=YES' } else { 'BIN=NO' }"
    $installResult = Invoke-AzVmCmd -RG $rg -VM $vm -Script $installScript -TimeoutSeconds 1800
    if ($installResult -notmatch 'EXITCODE=(0|3010)') {
        $installLogTail = Invoke-AzVmCmd -RG $rg -VM $vm -Script "if(Test-Path '$msiLog'){Get-Content '$msiLog' -Tail 40}else{'MSI-Log nicht gefunden'}"
        throw "[4b/4d] Entra Connect Installation fehlgeschlagen. Ergebnis: $installResult. Log auf VM: $msiLog`nLog-Ende:`n$(Get-TextPreview $installLogTail 40)"
    }
    if ($installResult -match 'EXITCODE=3010') {
        Write-Host "[4b/4d] Installer verlangt Neustart – VM wird neu gestartet." -ForegroundColor Yellow
        az vm restart --resource-group $rg --name $vm --no-wait 2>$null
        if ($LASTEXITCODE -ne 0) {
            throw "[4b/4d] VM-Neustart nach Entra-Connect-Installation konnte nicht gestartet werden."
        }
        Wait-ForVmRunCommand -RG $rg -VM $vm -Label "[4b/4d] DC VM nach Entra-Connect-Neustart" -TimeoutMinutes 30
    }
    Step-Done "[4b/4d] ✓ Entra Connect Installer beendet ($installResult)"

    $svc2 = Invoke-AzVmCmd -RG $rg -VM $vm -Script $aadcStateScript
    if ($svc2 -match 'SERVICE=YES') { Write-Host "[4c/4d] ✓ ADSync-Dienst laeuft." -ForegroundColor Green }
    elseif ($svc2 -match 'PRODUCT=YES_SERVICE=NO') {
        Wait-ForEntraConnectConfiguration -RG $rg -VM $vm -DomainNetbios $domainNetbios
    }
    else {
        throw "[4c/4d] Entra Connect Installer ist durchgelaufen, aber ADSync wurde nicht initialisiert ($svc2). [5/6] wird nicht gestartet. Naechster Schritt: Entra Connect konfigurieren oder einen unattended Konfigurationsschritt ergaenzen. MSI-Log auf VM: $msiLog"
    }
}

# ── [5/6] Full Sync ───────────────────────────────────────────────────────────
Step-Start "[5/6] Entra Connect Full Sync starten ..."
$adSyncBootstrap = Get-AdSyncModuleBootstrap
$adSyncCheckScript = $adSyncBootstrap + @'
try {
    $svc = Get-Service ADSync -ErrorAction Stop
    if ($svc.Status -ne 'Running') {
        Start-Service ADSync -ErrorAction Stop
        $svc.WaitForStatus('Running', [TimeSpan]::FromMinutes(2))
        $svc.Refresh()
    }
    "READY:$($svc.Status)"
} catch {
    "NOT_READY:$($_.Exception.Message)"
}
'@
$adSyncCheck = Invoke-AzVmCmd -RG $rg -VM $vm -Script $adSyncCheckScript
if ($adSyncCheck -notmatch '^READY:') {
    throw "[5/6] ADSync ist nicht bereit: $adSyncCheck"
}

$adSyncAlreadyRanScript = $adSyncBootstrap + @'
try {
    $sched = Get-ADSyncScheduler
    if ($sched.LastSyncCycleEndTimeInUTC) { "ALREADY_SYNCED:$($sched.LastSyncCycleEndTimeInUTC)" } else { "NOT_SYNCED" }
} catch { "NOT_SYNCED" }
'@
$adSyncAlreadyRan = Invoke-AzVmCmd -RG $rg -VM $vm -Script $adSyncAlreadyRanScript

if ($adSyncAlreadyRan -match '^ALREADY_SYNCED:') {
    Write-Host "[5/6] Sync lief bereits erfolgreich ($($adSyncAlreadyRan -replace '^ALREADY_SYNCED:', '')), wird uebersprungen." -ForegroundColor Yellow
}
else {
    Invoke-AzVmRun -RG $rg -VM $vm -Script ($adSyncBootstrap + "`nStart-ADSyncSyncCycle -PolicyType Initial") -TimeoutSeconds 600
    Write-Host "[5/6] Sync laeuft – warte auf Abschluss..." -ForegroundColor Gray

    $try = 0
    while ($true) {
        $try++
        $state = Invoke-AzVmCmd -RG $rg -VM $vm -Script ($adSyncBootstrap + "`n`$s = Get-ADSyncConnectorRunStatus; if(`$s){`$s.RunState}else{'Idle'}")
        Write-Status "[5/6] Sync-Status: $state (Abfrage $try)"
        if ($state -eq 'Idle' -or $state -eq '') { break }
        Start-Sleep -Seconds 20
    }
}
Step-Done "[5/6] ✓ Sync abgeschlossen"

# ── [5b/6] VM-Groessen auf Ziel-Groesse verkleinern (optional) ────────────────
function Resize-LabVm {
    param(
        [Parameter(Mandatory)] [string] $RG,
        [Parameter(Mandatory)] [string] $VmName,
        [Parameter(Mandatory)] [string] $CurrentSize,
        [Parameter(Mandatory)] [string] $TargetSize
    )

    if ($CurrentSize -eq $TargetSize) {
        Write-Status "[5b/6] '$VmName' bleibt bei $CurrentSize (keine Ziel-Groesse konfiguriert oder bereits gleich)."
        return
    }

    Write-Status "[5b/6] Verkleinere '$VmName' von $CurrentSize auf $TargetSize (Stop -> Resize -> Start) ..."
    az vm deallocate --resource-group $RG --name $VmName | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "[5b/6] Deallocate von '$VmName' fehlgeschlagen (ExitCode $LASTEXITCODE)." }

    az vm resize --resource-group $RG --name $VmName --size $TargetSize | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "[5b/6] Resize von '$VmName' auf '$TargetSize' fehlgeschlagen (ExitCode $LASTEXITCODE)." }

    az vm start --resource-group $RG --name $VmName | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "[5b/6] Start von '$VmName' nach Resize fehlgeschlagen (ExitCode $LASTEXITCODE)." }

    Write-Status "[5b/6] ✓ '$VmName' laeuft jetzt als $TargetSize." Green
}

Step-Start "[5b/6] VM-Groessen auf Ziel-Groesse anpassen ..."
Resize-LabVm -RG $rg -VmName $vm -CurrentSize $params.parameters.vmSizeDc.value -TargetSize $vmSizeDcFinal
Resize-LabVm -RG $rg -VmName $clientVmName -CurrentSize $params.parameters.vmSizeClient.value -TargetSize $vmSizeClientFinal
Step-Done "[5b/6] ✓ VM-Groessen geprueft/angepasst"

# ── [6/6] CA Policies ─────────────────────────────────────────────────────────
function Test-NoSecurityDefaultsConflict {
    # Microsoft Entra erlaubt Security Defaults und Conditional Access nicht gleichzeitig -
    # ist Security Defaults aktiv, schlaegt jeder Versuch, eine CA-Policy anzulegen, mit
    # einem Konfliktfehler fehl. Diese Pruefung faengt das vorher ab, statt erst mitten in
    # 05-configure-ca.ps1 mit einem kryptischen az-rest-Fehler abzubrechen.
    #
    # Bewusst KEINE automatische Deaktivierung durchs Skript: das entfernt den Basisschutz
    # fuer ALLE User im Tenant, nicht nur die Lab-Testuser - das soll ein Mensch bewusst im
    # Entra Admin Center entscheiden. Das Skript prueft hier nur wiederholt nach, bis es
    # manuell deaktiviert wurde, und macht erst dann weiter.
    while ($true) {
        $policyJson = az rest --method get --uri "https://graph.microsoft.com/v1.0/policies/identitySecurityDefaultsEnforcementPolicy" -o json 2>$null
        if ($LASTEXITCODE -ne 0) {
            Write-Status "[6/6] Security-Defaults-Status konnte nicht gelesen werden (fehlende Graph-Berechtigung 'Policy.Read.All'?). Pruefung wird uebersprungen - CA-Policy-Erstellung schlaegt gleich ggf. mit Konfliktfehler fehl, falls Security Defaults doch aktiv sind." Yellow
            return
        }

        $policy = $policyJson | ConvertFrom-Json
        if (-not $policy.isEnabled) {
            return
        }

        Write-Host ""
        Write-Host "[6/6] Achtung: Security Defaults sind in diesem Tenant AKTIV." -ForegroundColor Yellow
        Write-Host "        Microsoft Entra erlaubt Security Defaults und Conditional Access NICHT gleichzeitig -" -ForegroundColor Yellow
        Write-Host "        die CA-Policy-Erstellung wuerde gleich mit einem Konfliktfehler abbrechen." -ForegroundColor Yellow
        Write-Host "        Bitte manuell deaktivieren: Entra Admin Center -> Microsoft Entra ID -> Uebersicht/Eigenschaften ->" -ForegroundColor Yellow
        Write-Host "        'Security defaults verwalten' -> Aus. (Kein automatisches Deaktivieren durchs Skript, weil das den" -ForegroundColor Yellow
        Write-Host "        Basisschutz fuer ALLE User im Tenant entfernt, nicht nur die Lab-Testuser.)" -ForegroundColor Yellow
        Write-Host ""
        $sdAnswer = Read-Host "Enter druecken, um erneut zu pruefen sobald deaktiviert - oder 'n' zum Abbrechen"
        if ($sdAnswer -match '^[nN]$') {
            throw "[6/6] Abbruch durch Benutzer - Security Defaults blockieren die CA-Policy-Erstellung."
        }
    }
}

Step-Start "[6/6] Conditional Access Policies konfigurieren ..."
if ($SkipConditionalAccess) {
    Write-Host "[6/6] Conditional Access wird wegen -SkipConditionalAccess uebersprungen." -ForegroundColor Yellow
}
else {
    # Die Graph-Aufrufe in 05-configure-ca.ps1 laufen gegen den Tenant der AKTUELLEN
    # az-Session, nicht gegen einen uebergebenen Parameter. Bei entkoppeltem Sync
    # (Entra Connect synct in einen anderen Tenant als den ARM-Tenant) muss die Session
    # deshalb hier erst in den echten Sync-Ziel-Tenant gewechselt werden.
    $currentTenantId = (az account show --query tenantId -o tsv 2>$null)
    if ($entraTenantId -ne $currentTenantId) {
        Write-Host ""
        Write-Host "[6/6] Aktuelle az-Session steckt im Tenant '$currentTenantId', Entra Connect synct aber in '$entraTenantId'." -ForegroundColor Yellow
        Write-Host "        Login-Wechsel in den richtigen Tenant wird jetzt angestossen ..." -ForegroundColor Yellow
        az login --tenant $entraTenantId --allow-no-subscriptions | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "[6/6] 'az login --tenant $entraTenantId' fehlgeschlagen. CA Policies wuerden sonst im falschen Tenant angelegt - Abbruch."
        }
    }

    Test-NoSecurityDefaultsConflict

    Write-Host ""
    Write-Host "[6/6] Conditional Access legt Policies im Tenant '$entraTenantId' an (MFA fuer alle: $($params.parameters.mfaForAll.value))." -ForegroundColor Yellow
    $caConfirm = Read-Host "Conditional Access jetzt konfigurieren? (y = ja, sonst uebersprungen)"
    if ($caConfirm -match '^[yY]$') {
        & "$PSScriptRoot/scripts/05-configure-ca.ps1" `
            -TenantId $entraTenantId `
            -CustomerName $customerName `
            -DomainName $domainName `
            -MfaForAll $params.parameters.mfaForAll.value `
            -AdminSessionHours $params.parameters.adminSessionHours.value `
            -UserSessionHours $params.parameters.userSessionHours.value
        Step-Done "[6/6] ✓ CA Policies aktiv"
    }
    else {
        Write-Host "[6/6] Conditional Access vom Benutzer nicht bestaetigt – wird uebersprungen." -ForegroundColor Yellow
    }
}

Write-Host ""
Write-Host "╔══════════════════════════════════════════╗" -ForegroundColor Green
Write-Host "║   ✓ Deployment abgeschlossen!            ║" -ForegroundColor Green
Write-Host "╚══════════════════════════════════════════╝" -ForegroundColor Green
Write-Host ""
Write-Host "Resource Group: $resourceGroupName"
Write-Host "DC:             $dcVmName  ($dcPrivateIp)"
Write-Host "Client:         $clientVmName  ($clientPrivateIp)"
Write-Host "Zugriff:        portal.azure.com → $resourceGroupName → VM → Connect → JIT"
Write-Host ""
