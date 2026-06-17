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

function Send-BackupNotification {
    param(
        [string]$SenderEmail,
        [string]$RecipientEmail,
        [string]$FirewallName,
        [string]$Timestamp,
        [bool]$Success,
        [string]$BlobPath = "",
        [string]$Hash     = "",
        [string]$ErrorMsg = ""
    )
    try {
        $token   = (Get-AzAccessToken -ResourceUrl "https://graph.microsoft.com" -ErrorAction Stop).Token
        $headers = @{ Authorization = "Bearer $token"; "Content-Type" = "application/json" }

        if ($Success) {
            $subject = "[OK] Firewall Backup - $FirewallName - $Timestamp"
            $content = "Backup erfolgreich abgeschlossen.`n`nFirewall:    $FirewallName`nZeitstempel: $Timestamp`nSHA-256:     $Hash`nBlob:        $BlobPath"
        } else {
            $subject = "[FEHLER] Firewall Backup - $FirewallName - $Timestamp"
            $content = "Backup FEHLGESCHLAGEN.`n`nFirewall:    $FirewallName`nZeitstempel: $Timestamp`nFehler:      $ErrorMsg"
        }

        $mailBody = @{
            message = @{
                subject      = $subject
                body         = @{ contentType = "Text"; content = $content }
                toRecipients = @(@{ emailAddress = @{ address = $RecipientEmail } })
            }
            saveToSentItems = $false
        } | ConvertTo-Json -Depth 6

        Invoke-RestMethod -Uri "https://graph.microsoft.com/v1.0/users/$SenderEmail/sendMail" -Method Post -Headers $headers -Body $mailBody | Out-Null
        Write-Log "E-Mail gesendet an $RecipientEmail"
    } catch {
        Write-Log "FEHLER E-Mail: $($_.Exception.Message)" "WARN"
    }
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
    $SenderEmail        = Get-AutomationVariable -Name "FW-Backup-SenderEmail"
    $SubscriptionId     = Get-AutomationVariable -Name "FW-Backup-SubscriptionId"
    Write-Log "Variables gelesen: Storage=$StorageAccountName RG=$StorageRG Container=$ContainerName Sub=$SubscriptionId"
} catch {
    Write-Log "FEHLER Variables: $($_.Exception.Message)" "ERROR"
    throw
}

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
# 3–7. BACKUP (Firewall, Export, Hash, Metadaten, Upload)
# ======================================================================

$timestamp     = Get-Date -Format "yyyyMMdd-HHmmss"
$BackupSuccess = $false
$LastError     = ""
$blobJson      = ""
$hash          = ""

try {

    # 3. FIREWALL LADEN
    Write-Log "Lade Firewall $FirewallName aus RG $FirewallResourceGroup..."
    $firewall = Get-AzFirewall -Name $FirewallName -ResourceGroupName $FirewallResourceGroup -ErrorAction Stop
    Write-Log "Firewall geladen: $($firewall.ProvisioningState)"

    # 4. EXPORT
    $tempDir  = if ($env:TEMP) { $env:TEMP } else { "/tmp" }
    $jsonFile = Join-Path $tempDir "$($FirewallName)_$timestamp.json"
    $metaFile = Join-Path $tempDir "$($FirewallName)_$timestamp.meta.json"

    Write-Log "Exportiere ARM-Template nach: $jsonFile"
    $exportParams = @{
        ResourceGroupName            = $FirewallResourceGroup
        Resource                     = @($firewall.Id)
        IncludeParameterDefaultValue = $true
        Force                        = $true
        Path                         = $jsonFile
    }
    Export-AzResourceGroup @exportParams | Out-Null

    if (-not (Test-Path $jsonFile)) { throw "Exportdatei wurde nicht erstellt." }
    $fileSizeKB = [math]::Round((Get-Item $jsonFile).Length / 1KB, 1)
    Write-Log "Export erfolgreich: $fileSizeKB KB"

    # 5. SHA-256
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    $bytes  = [System.IO.File]::ReadAllBytes($jsonFile)
    $hash   = -join ($sha256.ComputeHash($bytes) | ForEach-Object { $_.ToString("x2") })
    $sha256.Dispose()
    Write-Log "SHA-256: $hash"

    # 6. METADATEN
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

    # 7. STORAGE UPLOAD
    Write-Log "Baue Storage Context mit Managed Identity auf..."
    $ctx      = New-AzStorageContext -StorageAccountName $StorageAccountName -UseConnectedAccount -ErrorAction Stop
    $yearMonth = Get-Date -Format "yyyy/MM"
    $blobJson  = "$FirewallName/$yearMonth/$($FirewallName)_$timestamp.json"
    $blobMeta  = "$FirewallName/$yearMonth/$($FirewallName)_$timestamp.meta.json"

    Write-Log "Lade JSON hoch: $blobJson"
    Set-AzStorageBlobContent -File $jsonFile -Container $ContainerName -Blob $blobJson -Context $ctx -Force | Out-Null
    Write-Log "JSON Upload OK"

    Write-Log "Lade Metadaten hoch: $blobMeta"
    Set-AzStorageBlobContent -File $metaFile -Container $ContainerName -Blob $blobMeta -Context $ctx -Force | Out-Null
    Write-Log "Meta Upload OK"

    $BackupSuccess = $true

} catch {
    $LastError = $_.Exception.Message
    Write-Log "FEHLER: $LastError" "ERROR"
    Write-Log "Stack: $($_.ScriptStackTrace)" "ERROR"

} finally {

    # 8. E-MAIL (wird immer ausgefuehrt – Erfolg und Fehler)
    if ($SenderEmail -ne "" -and $NotificationEmail -ne "") {
        Send-BackupNotification `
            -SenderEmail    $SenderEmail `
            -RecipientEmail $NotificationEmail `
            -FirewallName   $FirewallName `
            -Timestamp      $timestamp `
            -Success        $BackupSuccess `
            -BlobPath       $blobJson `
            -Hash           $hash `
            -ErrorMsg       $LastError
    }
}

if (-not $BackupSuccess) {
    throw "Backup fehlgeschlagen: $LastError"
}

Write-Log "=== BACKUP ABGESCHLOSSEN ==="
Write-Log "Blob: $blobJson"
Write-Log "SHA-256: $hash"
