# Azure Firewall Backup – Setup Guide for AI Assistants

## What this project does

Automated monthly backup of Azure Firewall configurations as ARM templates to Azure Blob Storage. Runs via Azure Automation Runbook with a System-assigned Managed Identity (no stored credentials). Email notification on success and failure via the customer's Exchange Online — no external email service needed.

---

## Files overview

| File | Purpose |
|------|---------|
| `STARTEN.bat` | Entry point on Windows. Launches script 1, 2, or 3. |
| `Test-AzureFirewallBackupPaths.ps1` | READ-ONLY prerequisite check. Run first on any new customer. |
| `Export-AzureFirewallConfig.ps1` | Manual one-time export to local disk. Run to verify export works. |
| `Setup-FirewallBackupInfrastructure.ps1` | One-time setup per customer. Creates all Azure resources. |
| `Runbook-FirewallBackup.ps1` | Runs inside Azure Automation. Do NOT run locally. |

---

## Prerequisites

- Windows Server (customer VM) or Windows 10/11
- PowerShell 5.1+
- An Azure account with at least **Contributor** on the subscription (for setup)
- Internet access to Azure and PowerShell Gallery

The scripts auto-install required Az PowerShell modules (`Az.Accounts`, `Az.Network`, `Az.Storage`, `Az.Automation`, `Az.Resources`).

---

## Setup order (one-time per customer)

### Step 1 – Test prerequisites
```
STARTEN.bat -> [1]
```
Runs `Test-AzureFirewallBackupPaths.ps1`. Check that all tests are PASS or WARN. No FAILs should remain before proceeding.

### Step 2 – Verify manual export (optional but recommended)
```
STARTEN.bat -> [2]
```
Runs `Export-AzureFirewallConfig.ps1`. Downloads the ARM template locally. Confirms the export method works before automating it.

### Step 3 – Set up infrastructure
```
STARTEN.bat -> [3]
```
Runs `Setup-FirewallBackupInfrastructure.ps1`. Interactive prompts – the script proposes names based on the firewall name prefix, confirm or overwrite.

What gets created:
- **Resource Group**: `<PREFIX>-RG-BACKUP-01` (e.g. `EUAZ-RG-BACKUP-01`)
- **Storage Account**: `<prefix>stbackup01` (lowercase, max 24 chars)
- **Container**: `firewall-backups` (private, soft delete 90 days, versioning on)
- **Automation Account**: `<PREFIX>-AA-BACKUP-01` with System-assigned Managed Identity
- **RBAC assignments** (Least Privilege):
  - `Reader` on Firewall Resource Group
  - `Storage Blob Data Contributor` on the backup container
  - (If firewall uses a Policy in a separate RG: `Reader` on that RG too)
- **Az modules** imported into Automation Account (takes 10–20 min)
- **Runbook** `Backup-AzureFirewallConfig` uploaded and published
- **Monthly schedule** `Monthly-FirewallBackup` (1st of month, 02:00 UTC)
- **Automation Variables** (see below)

### Step 4 – Wait for modules, then test run
After setup, wait 10–20 minutes for the Az modules to finish importing. Then:

> Azure Portal → Automation Accounts → `<NAME>` → Runbooks → `Backup-AzureFirewallConfig` → Start

Check the **Output** tab. Expected log entries:
```
[START]
Verbinde mit Managed Identity...
Managed Identity OK
Lese Automation Variables...
Firewall aus Variable: <name> / <rg>
Subscription gesetzt: <id>
Lade Firewall <name>...
Firewall geladen: Succeeded
Exportiere ARM-Template nach: ...
Export erfolgreich: X KB
SHA-256: <hash>
Metadaten erstellt
Baue Storage Context mit Managed Identity auf...
Lade JSON hoch: ...
JSON Upload OK
Lade Metadaten hoch: ...
Meta Upload OK
E-Mail gesendet an UCPI@arineo.com
=== BACKUP ABGESCHLOSSEN ===
```

On failure, the log ends with `[ERROR]` lines and an email is still sent to `FW-Backup-NotificationEmail` with subject `[FEHLER] Firewall Backup - ...`.

---

## Automation Variables (set by Setup script)

| Variable | Encrypted | Content |
|----------|-----------|---------|
| `FW-Backup-SubscriptionId` | No | Azure Subscription GUID |
| `FW-Backup-FirewallName` | No | Name of the Azure Firewall |
| `FW-Backup-FirewallRG` | No | Resource Group of the Firewall |
| `FW-Backup-StorageAccount` | No | Storage Account name |
| `FW-Backup-StorageRG` | No | Resource Group of the Storage Account |
| `FW-Backup-ContainerName` | No | Blob container name |
| `FW-Backup-SenderEmail` | No | Sender mailbox in the customer tenant (e.g. `it-backup@kunde.de`) |
| `FW-Backup-NotificationEmail` | No | Recipient email at Arineo (e.g. `UCPI@arineo.com`) |

To update a variable: Azure Portal → Automation Account → Variables → click variable → Edit value.

---

## Backup file structure in Blob Storage

```
firewall-backups/
  <FirewallName>/
    <YYYY>/
      <MM>/
        <FirewallName>_<yyyyMMdd-HHmmss>.json       <- ARM template
        <FirewallName>_<yyyyMMdd-HHmmss>.meta.json  <- metadata + SHA-256
```

---

## RBAC – why these exact roles

The Managed Identity uses **least privilege**:

- `Reader` on Firewall RG → allows `Get-AzFirewall` and `Export-AzResourceGroup`
- `Storage Blob Data Contributor` on the container (not account level) → allows blob upload via OAuth token; does NOT require `Microsoft.Storage/storageAccounts/read`

> **Important**: The Runbook uses `New-AzStorageContext -UseConnectedAccount` (OAuth/Managed Identity) to connect to storage — NOT `Get-AzStorageAccount`. This is intentional: `Get-AzStorageAccount` requires `storageAccounts/read` at account scope, which would be over-privileged.

---

## Email notifications (Exchange Online via Graph API)

Email is sent from a mailbox in the **customer's tenant** to `UCPI@arineo.com` via Microsoft Graph API. No external email service is needed.

### How it works

The Runbook uses the existing Managed Identity to acquire a Graph API token at runtime and calls `POST /users/{senderEmail}/sendMail` against the customer's Exchange Online.

- Success: subject `[OK] Firewall Backup - <name> - <timestamp>`
- Failure: subject `[FEHLER] Firewall Backup - <name> - <timestamp>` — sent even when backup fails

### Prerequisites per customer

1. **Sender mailbox** exists in the customer tenant (a Shared Mailbox is sufficient — no license needed)
2. **Mail.Send permission** granted to the Managed Identity — the Setup script does this automatically
3. *(Recommended)* **ApplicationAccessPolicy** to restrict the Managed Identity to the sender mailbox only:
   ```powershell
   # Run in Exchange Online Admin PowerShell of the customer tenant
   # Get the Managed Identity App ID from: Azure AD -> Enterprise Applications -> <AutomationAccountName>
   New-ApplicationAccessPolicy `
       -AppId        "<MI-AppId>" `
       -PolicyScopeGroupId "<senderEmail>" `
       -AccessRight  RestrictAccess `
       -Description  "FW-Backup: restrict to sender mailbox"
   ```
   Without this policy, the Managed Identity can technically send as any mailbox in the tenant.

### If email stays disabled

Leave the sender address empty during setup. The Runbook logs all results to the Azure Automation Job output — visible under:
> Azure Portal → Automation Accounts → `<NAME>` → Jobs → select job → Output

---

## Multi-customer usage

The setup is fully interactive — each run selects subscription, firewall, and names independently. To set up backup for a second customer:

1. Log in to the customer's Azure tenant (`Connect-AzAccount`)
2. Run `STARTEN.bat -> [3]` again
3. Select the correct subscription and firewall when prompted
4. All resources will be created in that tenant with the correct prefix

Each customer gets their own isolated Automation Account, Storage, and RBAC assignments.

---

## Updating the Runbook

If `Runbook-FirewallBackup.ps1` changes, re-run `Setup-FirewallBackupInfrastructure.ps1`. It detects the existing Runbook and updates it (uses `Import-AzAutomationRunbook ... -Force` + `Publish`).

Alternatively, in the Azure Portal:
> Automation Account → Runbooks → `Backup-AzureFirewallConfig` → Edit → Updas muss glaube ich mein load file → Publish

---

## Known issues and fixes applied

| Issue | Fix |
|-------|-----|
| `$input` used as variable in `Select-FromList` | Renamed to `$userInput` — `$input` is a reserved PowerShell automatic variable |
| Backtick line continuation in `Export-AzureFirewallConfig.ps1` | Replaced with splatting (`@params`) — backticks break when copying WSL→Windows (UTF-8 non-breaking spaces) |
| `Microsoft.Storage/storageAccounts/read` denied in Runbook | Use `New-AzStorageContext -UseConnectedAccount` instead of `Get-AzStorageAccount` |
| `PrincipalNotFound` RBAC error after creating Managed Identity | Added `Start-Sleep -Seconds 30` for AAD replication + `-PrincipalType ServicePrincipal` |
| `DayOfMonth` not supported in older Az.Automation | Removed; use `MonthInterval=1` with fallback to `WeekInterval=4` |
| `DeleteRetentionPolicyDays` parameter not found | Use `Enable-AzStorageBlobDeleteRetentionPolicy` instead |
| SendGrid key visible on screen during input | Changed to `Read-Host -AsSecureString` with BSTR conversion |
| `$miObjectId` could be null if MI not ready | Added explicit null check with `exit 1` and helpful error message |

---

## Security notes

- SendGrid API key is stored **encrypted** in Azure Automation Variables
- Storage Account: HTTPS-only, TLS 1.2 minimum, no public blob access
- Blob container: private (no anonymous access), soft delete 90 days, versioning enabled
- RBAC is scoped to container level (not subscription or account level)
- No credentials are stored in code or scripts — all secrets via Automation Variables
