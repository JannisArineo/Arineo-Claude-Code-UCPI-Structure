#Requires -Version 5.1
<#
.SYNOPSIS
    Azure Automation Runbook: Sichert Azure Firewall Konfiguration in Blob Storage.
#>

param(
    [string]$FirewallName          = "",
    [string]$FirewallResourceGroup = ""
)

$ErrorActionPreference = "Continue"

function Write-Log([string]$Msg, [string]$Level = "INFO") {
    Write-Output "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] [$Level] $Msg"
}

# ======================================================================
# 1. MANAGED IDENTITY LOGIN
# ======================================================================

Write-Log "=== START ==="
Write-Log "Verbinde mit Managed Identity..."
try {
    Connect-AzAccount -Identity -ErrorAction Stop | Out-Null
    Write-Log "Managed Identity OK"
} catch {
    Write-Log "FEHLER Login: $($_.Exception.Message)" "ERROR"
    throw
}

# ======================================================================
# 2. KONFIGURATION
# ======================================================================

Write-Log "Lese Automation Variables..."
try {
    $StorageAccountName = Get-AutomationVariable -Name "FW-Backup-StorageAccount"
    $StorageRG          = Get-AutomationVariable -Name "FW-Backup-StorageRG"
    $ContainerName      = Get-AutomationVariable -Name "FW-Backup-ContainerName"
    $NotificationEmail  = Get-AutomationVariable -Name "FW-Backup-NotificationEmail"
    $SubscriptionId     = Get-AutomationVariable -Name "FW-Backup-SubscriptionId"
    Write-Log "Variables gelesen: Storage=$StorageAccountName RG=$StorageRG Container=$ContainerName Sub=$SubscriptionId"
} catch {
    Write-Log "FEHLER Variables: $($_.Exception.Message)" "ERROR"
    throw
}

$SendGridKey = ""
try { $SendGridKey = Get-AutomationVariable -Name "FW-Backup-SendGridKey" } catch { Write-Log "Kein SendGrid Key" }

if (-not $FirewallName) {
    try {
        $FirewallName          = Get-AutomationVariable -Name "FW-Backup-FirewallName"
        $FirewallResourceGroup = Get-AutomationVariable -Name "FW-Backup-FirewallRG"
        Write-Log "Firewall aus Variable: $FirewallName / $FirewallResourceGroup"
    } catch {
        Write-Log "FEHLER Firewall-Variable: $($_.Exception.Message)" "ERROR"
        throw
    }
}

try {
    Set-AzContext -SubscriptionId $SubscriptionId -ErrorAction Stop | Out-Null
    Write-Log "Subscription gesetzt: $SubscriptionId"
} catch {
    Write-Log "FEHLER Subscription: $($_.Exception.Message)" "ERROR"
    throw
}

# ======================================================================
# 3. FIREWALL LADEN
# ======================================================================

Write-Log "Lade Firewall $FirewallName aus RG $FirewallResourceGroup..."
try {
    $firewall = Get-AzFirewall -Name $FirewallName -ResourceGroupName $FirewallResourceGroup -ErrorAction Stop
    Write-Log "Firewall geladen: $($firewall.ProvisioningState)"
} catch {
    Write-Log "FEHLER Firewall laden: $($_.Exception.Message)" "ERROR"
    throw
}

# ======================================================================
# 4. EXPORT
# ======================================================================

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$tempDir   = $env:TEMP
if (-not $tempDir) { $tempDir = "/tmp" }
$jsonFile  = Join-Path $tempDir "$($FirewallName)_$timestamp.json"
$metaFile  = Join-Path $tempDir "$($FirewallName)_$timestamp.meta.json"

Write-Log "Temp-Verzeichnis: $tempDir"
Write-Log "Export-Pfad: $jsonFile"

Write-Log "Exportiere ARM-Template..."
try {
    $exportParams = @{
        ResourceGroupName            = $FirewallResourceGroup
        Resource                     = @($firewall.Id)
        IncludeParameterDefaultValue = $true
        Force                        = $true
        Path                         = $jsonFile
    }
    Export-AzResourceGroup @exportParams | Out-Null

    if (Test-Path $jsonFile) {
        $fileSizeKB = [math]::Round((Get-Item $jsonFile).Length / 1KB, 1)
        Write-Log "Export erfolgreich: $fileSizeKB KB"
    } else {
        Write-Log "FEHLER: Exportdatei wurde nicht erstellt!" "ERROR"
        throw "Export fehlgeschlagen - Datei nicht vorhanden"
    }
} catch {
    Write-Log "FEHLER Export: $($_.Exception.Message)" "ERROR"
    Write-Log "Stack: $($_.ScriptStackTrace)" "ERROR"
    throw
}

# ======================================================================
# 5. SHA-256
# ======================================================================

try {
    $sha256    = [System.Security.Cryptography.SHA256]::Create()
    $bytes     = [System.IO.File]::ReadAllBytes($jsonFile)
    $hash      = -join ($sha256.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") })
    $sha256.Dispose()
    Write-Log "SHA-256: $hash"
} catch {
    Write-Log "FEHLER Hash: $($_.Exception.Message)" "ERROR"
    throw
}

# ======================================================================
# 6. METADATEN
# ======================================================================

try {
    $meta = [ordered]@{
        ExportTimestamp = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        FirewallName    = $FirewallName
        FirewallRG      = $FirewallResourceGroup
        SubscriptionId  = $SubscriptionId
        FileSizeKB      = $fileSizeKB
        SHA256          = $hash
    }
    $meta | ConvertTo-Json | Out-File -FilePath $metaFile -Encoding UTF8
    Write-Log "Metadaten erstellt"
} catch {
    Write-Log "FEHLER Metadaten: $($_.Exception.Message)" "ERROR"
}

# ======================================================================
# 7. STORAGE UPLOAD
# ======================================================================

Write-Log "Baue Storage Context mit Managed Identity auf..."
try {
    $ctx = New-AzStorageContext -StorageAccountName $StorageAccountName -UseConnectedAccount -ErrorAction Stop
    Write-Log "Storage Context erstellt (Managed Identity)"
} catch {
    Write-Log "FEHLER Storage Context: $($_.Exception.Message)" "ERROR"
    throw
}
$yearMonth = Get-Date -Format "yyyy/MM"
$blobJson  = "$FirewallName/$yearMonth/$($FirewallName)_$timestamp.json"
$blobMeta  = "$FirewallName/$yearMonth/$($FirewallName)_$timestamp.meta.json"

Write-Log "Lade JSON hoch: $blobJson"
try {
    $uploadParams = @{
        File      = $jsonFile
        Container = $ContainerName
        Blob      = $blobJson
        Context   = $ctx
        Force     = $true
    }
    Set-AzStorageBlobContent @uploadParams | Out-Null
    Write-Log "JSON Upload OK"
} catch {
    Write-Log "FEHLER JSON Upload: $($_.Exception.Message)" "ERROR"
    throw
}

Write-Log "Lade Metadaten hoch: $blobMeta"
try {
    $uploadParams2 = @{
        File      = $metaFile
        Container = $ContainerName
        Blob      = $blobMeta
        Context   = $ctx
        Force     = $true
    }
    Set-AzStorageBlobContent @uploadParams2 | Out-Null
    Write-Log "Meta Upload OK"
} catch {
    Write-Log "FEHLER Meta Upload: $($_.Exception.Message)" "ERROR"
}

# ======================================================================
# 8. E-MAIL
# ======================================================================

if ($SendGridKey -ne "") {
    Write-Log "Sende E-Mail an $NotificationEmail..."
    try {
        $subject  = "[OK] Firewall Backup - $FirewallName - $(Get-Date -Format 'dd.MM.yyyy')"
        $bodyText = "Backup erfolgreich.`nFirewall: $FirewallName`nZeitstempel: $timestamp`nSHA-256: $hash`nBlob: $blobJson"
        $emailBody = @{
            personalizations = @(@{ to = @(@{ email = $NotificationEmail }) })
            from    = @{ email = "firewall-backup@arineo.com"; name = "Azure Firewall Backup" }
            subject = $subject
            content = @(@{ type = "text/plain"; value = $bodyText })
        } | ConvertTo-Json -Depth 6

        $mailParams = @{
            Uri     = "https://api.sendgrid.com/v3/mail/send"
            Method  = "Post"
            Headers = @{ Authorization = "Bearer $SendGridKey"; "Content-Type" = "application/json" }
            Body    = $emailBody
        }
        Invoke-RestMethod @mailParams | Out-Null
        Write-Log "E-Mail gesendet"
    } catch {
        Write-Log "FEHLER E-Mail: $($_.Exception.Message)" "WARN"
    }
}

Write-Log "=== BACKUP ABGESCHLOSSEN ==="
Write-Log "Blob: $blobJson"
Write-Log "SHA-256: $hash"
