# Deployment Report – {{CUSTOMER_NAME}}

**Datum:** {{DATE}}
**Erstellt von:** Claude Code – Hybrid Identity Lab Assistant
**Tenant:** arineoplayground.onmicrosoft.com

---

## Deployed Ressourcen

| Ressource | Name | IP |
|---|---|---|
| Resource Group | {{RESOURCE_GROUP}} | – |
| DC VM | {{DC_VM_NAME}} | 10.100.0.10 |
| Client VM | {{CLIENT_VM_NAME}} | 10.100.0.20 |
| Virtual Network | {{VNET_NAME}} | 10.100.0.0/24 |
| Key Vault | {{KEYVAULT_NAME}} | – |

---

## Testuser

| UPN | Anzeigename |
|---|---|
{{TESTUSER_TABLE}}

Passwörter: im Key Vault `{{KEYVAULT_NAME}}` hinterlegt. Änderung beim ersten Login erzwungen.

---

## Conditional Access Policies

| Policy | Status |
|---|---|
| MFA für alle Benutzer | {{MFA_STATUS}} |
| Admin Session ({{ADMIN_SESSION_HOURS}}h) | Aktiv |
| User Session ({{USER_SESSION_HOURS}}h) | Aktiv |

---

## Entra Connect Sync

- **Status:** {{SYNC_STATUS}}
- **Letzte Synchronisation:** {{LAST_SYNC}}
- **Synchronisierte Objekte:** {{SYNC_COUNT}}

---

## Zugriff auf VMs

Zugriff ausschließlich via **JIT Access**:

1. Azure Portal öffnen
2. Resource Group `{{RESOURCE_GROUP}}` → VM auswählen
3. Connect → Request JIT Access → RDP-Datei herunterladen

---

## Nächste Schritte

- [ ] Login-Test mit Testuser durchführen
- [ ] MFA-Registrierung für Testuser anstoßen
- [ ] Entra Connect Sync-Status in 24h erneut prüfen
- [ ] Nach Abschluss: Teardown mit `teardown.ps1 -CustomerName {{CUSTOMER_NAME}}`
