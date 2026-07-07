# Hybrid Identity Lab

## Voraussetzungen (lokale Installation)

Vor dem ersten Start pruefen, ob folgendes auf der ausfuehrenden Maschine installiert ist. Falls nicht, AI-Assistenten sollen es selbst installieren (oder anbieten) statt nur den Fehler zu melden:

- **Azure CLI (`az`)**: Pruefen mit `az version`. Falls nicht gefunden:
  `winget install --id Microsoft.AzureCLI -e --source winget --accept-package-agreements --accept-source-agreements`
  (`--source winget` verhindert einen haengenden msstore-Zustimmungs-Dialog). Nach der Installation ist `az` evtl. erst in einem neuen Terminal im PATH; als Workaround in der aktuellen Session:
  `$env:Path += ";C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin"`
- **PowerShell 7+ (`pwsh`)**: `deploy.ps1` wird mit `pwsh` ausgefuehrt. Pruefen mit `pwsh -v`. Falls nicht vorhanden:
  `winget install --id Microsoft.PowerShell -e --source winget --accept-package-agreements --accept-source-agreements`
- **Bicep CLI**: wird von `az` bei Bedarf automatisch nachinstalliert (`az bicep install`), keine separate Installation noetig.

Danach `az login` (siehe [Azure-Anmeldung starten](#3-azure-anmeldung-starten)) bevor irgendein Deployment-Schritt laeuft.

Dieses Projekt baut eine Azure-Testumgebung fuer Hybrid Identity auf:

- Resource Group, VNet, NSG, KeyVault
- Domain Controller VM
- Client VM
- lokale AD-Domain
- Lab-Testuser
- Microsoft Entra Connect Installation
- optionaler Sync- und Conditional-Access-Teil

Die Doku ist bewusst AI-neutral. Jeder Assistent soll mit dieser Datei arbeiten koennen, nicht nur Claude.

## Schnellstart fuer AI-Assistenten

Wenn ein Kunde/Benutzer sagt "Ich will das Hybrid Lab starten" (oder aehnlich), dann **nicht direkt deployen**, sondern:

0. Diese README lesen, dann `bicep/parameters/generated/*.json` lesen. Nichts aus Dateinamen, altem Chat-Kontext oder Beispieldateien raten.
   - `bicep/parameters/Examples/*.json` sind nur Beispiele, kein Zielkunde. Auch wenn dort schon ein Kundenname steht (z.B. `shopapotheke`), muss der echte Zielkunde trotzdem bestaetigt werden.
   - Falls `generated/` leer ist, existiert noch keine echte Parameterdatei fuer diesen Lauf.
1. Pflichtfragen stellen: Kunde/Lab-Name, lokale AD-Domain, Tenant, Subscription, voller Hybrid-Modus oder `-SkipEntraConnect`, Anzahl Testuser, MFA/CA-Defaults behalten? Details siehe [AI-Startablauf fuer Kunden](#ai-startablauf-fuer-kunden).
2. Parameterdatei aus den Antworten unter `bicep/parameters/generated/<date>-<customerName>.json` erstellen oder eine vorhandene passende Datei bestaetigen. Zusammenfassung (Kunde, Domain, Tenant, Subscription, Modus, Resource Group) vor dem Start zeigen.
3. Azure-Login starten: `az login --use-device-code --tenant "<tenant-id>"`, danach `az account set --subscription "<subscription-id>"` und Account pruefen.
4. Immer beide Startwege anbieten (Assistent fuehrt `deploy.ps1` aus und ueberwacht, oder Benutzer startet selbst im Terminal). Aufruf siehe [Deployment starten](#deployment-starten).

Waehrend des Laufs: Fehler und Checkpoints beobachten, keine Passwoerter im Chat abfragen (nur das Script fragt per SecureString), keine Loeschaktion ohne explizite Bestaetigung.

## Wichtig fuer AI-Assistenten

Vor jeder Aktion:

1. Lies diese `README.md`.
2. Lies die konkrete Parameterdatei unter `bicep/parameters/generated/*.json`.
   Wenn keine generierte Datei existiert, lies die Beispielparameter unter `bicep/parameters/examples/*.json`.
3. Pruefe, ob der angegebene Kunde wirklich der Zielkunde ist.
4. Pruefe Tenant und Subscription mit dem Benutzer.
5. Fuehre keine Loeschaktion ohne explizite Bestaetigung aus.
6. Speichere keine Passwoerter in Git oder Markdown.

Nicht raten:

- `customerName` kommt aus der Parameterdatei.
- `domainName` kommt aus der Parameterdatei.
- Resource Group wird aus `customerName` abgeleitet: `rg-hybrid-lab-<customerName>`.
- VM-Namen werden abgeleitet: `vm-dc-<customerName>` und `vm-client-<customerName>`.

Wenn die Parameterdatei z.B. `shopapotheke` enthaelt, ist das nur richtig, wenn genau dieses Lab gemeint ist.

## AI-Startablauf fuer Kunden

Wenn ein Kunde oder Benutzer sagt:

```text
Ich will das Hybrid Lab starten.
```

dann arbeitet der AI-Assistent nach diesem Ablauf. Nicht direkt deployen.

### 1. Pflichtfragen stellen

Der Assistent fragt kurz und konkret:

```text
1. Fuer welchen Kunden/Lab-Namen soll das Lab erstellt werden?
2. Welche lokale AD-Domain soll verwendet werden? Beispiel: kunde.local
3. Welche Tenant ID oder Tenant Domain soll verwendet werden?
4. Welche Subscription ID oder Subscription Name soll verwendet werden?
5. Soll der komplette Hybrid-Teil mit Entra Connect/Sync/CA laufen oder erstmal nur der lokale Teil?
6. Wie viele Testuser? Standard ist 10.
7. Sollen MFA/Conditional-Access-Werte beim Standard bleiben?
   Standard: MFA fuer alle, Admin Session 4h, User Session 8h.
```

Wenn der Benutzer die Werte nicht kennt, hilft der Assistent beim Finden:

```bash
az account show --query "{TenantId:tenantId, SubscriptionName:name, SubscriptionId:id, State:state, User:user.name}" -o table
az account list -o table
```

Wichtig:

- Keine Passwoerter im Chat abfragen.
- Passwoerter werden nur vom Script per SecureString/Terminal abgefragt.
- Vor Deployment immer Zielkunde, Tenant, Subscription und Resource Group zusammenfassen.
- Wenn Entra-Rechte fehlen, `-SkipEntraConnect` anbieten.

### 2. Parameterdatei pruefen oder erstellen

Der Assistent liest zuerst vorhandene Dateien unter:

```text
bicep/parameters/generated/*.json
```

Wenn keine passende Parameterdatei existiert, nutzt er fuer einen schnellen Lab-Test `bicep/parameters/examples/shopapotheke.lab.json`
oder erstellt fuer einen neuen Kunden eine neue Datei aus `bicep/parameters/template.json`.

Regeln:

- `customerName` kurz und ohne Leerzeichen.
- `domainName` z.B. `kunde.local`.
- `domainNetbios` maximal 15 Zeichen.
- Resource Group wird automatisch `rg-hybrid-lab-<customerName>`.

Vor dem Start zeigt der Assistent eine Zusammenfassung:

```text
Kunde:          <customerName>
Lokale Domain:  <domainName>
NetBIOS:        <domainNetbios>
Tenant:         <tenant-id-or-domain>
Subscription:   <subscription-id-or-name>
Modus:          Vollstaendig oder -SkipEntraConnect
Resource Group: rg-hybrid-lab-<customerName>
```

### 3. Azure-Anmeldung starten

Wenn der Assistent Tools/Terminal ausfuehren darf, startet er die Anmeldung fuer den Benutzer:

```bash
az login --use-device-code --tenant "<tenant-id>"
```

Der Benutzer meldet sich im Browser mit dem angezeigten Device Code an. Danach setzt der Assistent die Subscription:

```bash
az account set --subscription "<subscription-id>"
az account show --query "{TenantId:tenantId, SubscriptionName:name, SubscriptionId:id, State:state, User:user.name}" -o table
```

Wenn der Benutzer lieber selbst arbeitet, gibt der Assistent stattdessen genau diese Login-Befehle aus.

### 4. Immer zwei Startwege anbieten

Der Assistent muss immer beide Optionen anbieten.

Option A: Assistent startet und ueberwacht das Script:

```text
Ich kann die Azure-Anmeldung starten und danach deploy.ps1 fuer dich ausfuehren.
Ich passe auf Fehler und Checkpoints auf.
```

Option B: Benutzer fuehrt selbst aus:

```text
Du kannst das Script auch selbst im Terminal starten. Dann siehst du alle Ausgaben live.
```

Vollstaendiger Hybrid-Lauf:

```bash
pwsh ./deploy.ps1 \
  -ParametersFile "./bicep/parameters/generated/<date>-<customerName>.json" \
  -TenantId "<tenant-id>" \
  -SubscriptionId "<subscription-id>"
```

Nur lokaler AD-/Client-Teil ohne Entra-Rechte:

```bash
pwsh ./deploy.ps1 \
  -ParametersFile "./bicep/parameters/generated/<date>-<customerName>.json" \
  -TenantId "<tenant-id>" \
  -SubscriptionId "<subscription-id>" \
  -SkipEntraConnect
```

### 5. Waehrend des Laufs

Der Assistent:

- beobachtet Fehler und Checkpoints,
- erklaert die erste echte Fehlermeldung,
- startet keine Loeschung ohne explizite Bestaetigung,
- weist bei Entra Connect auf benoetigte Rollen hin,
- empfiehlt `-SkipEntraConnect`, wenn Entra-Rechte fehlen,
- laesst den Benutzer bei langen Azure-Schritten nicht ohne Status stehen.

## Aktueller Beispiel-Kontext

Der bisher verwendete Playground-Kontext war:

```text
Tenant Domain:   arineoplayground.onmicrosoft.com
Tenant ID:       cd99a2f9-ec6c-429c-8b14-987f60fa92ac
Subscription:    UCPI_Testsubsription
Subscription ID: f2acec2a-69b8-4c63-9224-b98bcd390f62
```

Das ist ein Beispiel/Arbeitskontext. Fuer einen echten Kunden immer neu bestaetigen.

## Projektstruktur

```text
deploy.ps1                         Hauptablauf
teardown.ps1                       Loescht die Resource Group
bicep/main.bicep                   Subscription-Level Deployment
bicep/modules/*.bicep              VNet, NSG, KeyVault, VMs
bicep/parameters/template.json     Parameter-Vorlage
bicep/parameters/examples/*.json   lauffaehige Beispiel-Szenarien ohne Secrets
bicep/parameters/generated/*.json  lokale konkrete Szenarien, gitignored
scripts/02-create-testusers.ps1    legt Lab-Testuser in OU=LabUsers an
scripts/06-ensure-local-ad-testusers.ps1 setzt lokale Testuser idempotent
scripts/07-ensure-domain-join-account.ps1 erstellt Domain-Join-Konto
scripts/08-configure-client-domain.ps1 setzt Client-DNS und Domain Join
scripts/09-test-client-domain-login.ps1 prueft lokalen Testuser-Login
scripts/05-configure-ca.ps1        Conditional Access via Microsoft Graph
data/usernames.json                Namenspool fuer Lab-Testuser
reports/template.md                Report-Vorlage
```

## Parameterdatei

Eine konkrete Beispiel-Parameterdatei sieht so aus:

```json
{
  "parameters": {
    "customerName": { "value": "shopapotheke" },
    "domainName": { "value": "shopapotheke.local" },
    "domainNetbios": { "value": "SHOPAPOTHEKE" },
    "location": { "value": "westeurope" },
    "vmSizeDc": { "value": "Standard_D2s_v3" },
    "vmSizeClient": { "value": "Standard_D2s_v3" },
    "adminUsername": { "value": "labadmin" },
    "testUserCount": { "value": 10 },
    "mfaForAll": { "value": true },
    "adminSessionHours": { "value": 4 },
    "userSessionHours": { "value": 8 }
  }
}
```

Regeln:

- `customerName`: kurz, eindeutig, ohne Leerzeichen.
- `domainName`: lokale AD-Domain, z.B. `kunde.local`.
- `domainNetbios`: maximal 15 Zeichen, Grossbuchstaben empfohlen.
- `testUserCount`: Anzahl der Lab-Testuser.

## Deployment starten

Aus dem Projektordner, mit der passenden Parameterdatei:

```bash
pwsh ./deploy.ps1 \
  -ParametersFile "./bicep/parameters/generated/<date>-<customerName>.json" \
  -TenantId "<tenant-id>" \
  -SubscriptionId "<subscription-id>"
```

In bash wird `\` fuer Zeilenfortsetzung verwendet. PowerShell-Backticks funktionieren in bash nicht.

Das Skript fragt interaktiv:

- VM Admin-Passwort, nur wenn Infrastruktur neu gebaut werden muss
- DSRM Safe-Mode Passwort, nur wenn der DC neu promoted werden muss

Lokalen Teil ohne Entra-Rechte ausfuehren:

```bash
pwsh ./deploy.ps1 \
  -ParametersFile "./bicep/parameters/generated/<date>-<customerName>.json" \
  -TenantId "<tenant-id>" \
  -SubscriptionId "<subscription-id>" \
  -SkipEntraConnect
```

Dieser Modus laesst Entra Connect, Full Sync und Conditional Access aus, prueft aber den lokalen AD-/Client-Teil.

## Ablauf von `deploy.ps1`

```text
[1/6] Bicep Infrastruktur
      Deployt Resource Group, Netzwerk, KeyVault, DC-VM und Client-VM.
      Zeigt regelmaessige Statuszeilen mit Laufzeit und Azure-State.
      Wird nur uebersprungen, wenn Resource Group und beide VMs existieren.

[2/6] Domain Controller
      Installiert AD DS und promoted die DC-VM.
      Wartet danach auf echte VM/RunCommand/AD-DS-Bereitschaft.
      Kein starrer 3-Minuten-Timer mehr.

[3/6] Lokales AD + Client-Test
      Legt Testuser in OU=LabUsers an oder aktualisiert sie.
      Credentials werden lokal unter secrets/ abgelegt (gitignored).
      Setzt Client-DNS auf den DC.
      Joint die Client-VM in die Domain, falls noch noetig.
      Prueft Login mit lokalem AD-Testuser.
      Schreibt einen lokalen Validierungsreport nach reports/generated/.
      Built-in Accounts wie Administrator, Guest und krbtgt werden nicht mitgezaehlt.

[4/6] Entra Connect
      Prueft ADSync.
      Laedt MSI per BITS herunter, mit sichtbaren Statuszeilen.
      Fuehrt MSI mit Log aus: C:\Temp\AzureADConnect-install.log
      Wenn das Produkt installiert ist, aber ADSync fehlt, fuehrt [4d/4d]
      durch die manuelle Wizard-Konfiguration auf der VM.

[5/6] Full Sync
      Startet nur, wenn ADSync wirklich bereit ist.

[6/6] Conditional Access
      Erstellt Policies ueber Microsoft Graph via Azure CLI / az rest.
      Benoetigt keine Microsoft.Graph PowerShell-Module.
      Kann mit -SkipConditionalAccess uebersprungen werden.
```

## Bekannte Grenze: Entra Connect

Die MSI-Installation allein ist keine vollstaendige Entra-Connect-Konfiguration.
Der Installer legt das Produkt ab. Der Wizard initialisiert danach die Sync-Konfiguration und den `ADSync`-Dienst.

Wenn das Skript meldet:

```text
Entra Connect ist installiert, aber noch nicht konfiguriert
```

dann ist das kein Bicep- oder Download-Fehler. Das Skript wartet dann in `[4d/4d]` und zeigt die Schritte:

- Azure Portal > Resource Group > DC-VM > Connect / Bastion oder RDP/JIT
- `C:\Program Files\Microsoft Azure Active Directory Connect\AzureADConnect.exe` starten
- Express settings verwenden
- Microsoft Entra: Konto mit Rolle `Hybrid Identity Administrator`
- AD DS: `<DOMAINNETBIOS>\labadmin` mit dem VM/Admin-Passwort
- Wizard abschliessen, danach im Terminal Enter druecken

Wenn die Diagnose zeigt:

```text
Microsoft Entra Connect Sync ist als Produkt installiert, aber der ADSync-Dienst fehlt
```

dann war der MSI-Teil erfolgreich, aber der Sync-Dienst wurde noch nicht initialisiert. Das ist ein erwartbarer Zwischenzustand bei einer reinen MSI-Installation. Der naechste Architektur-Schritt ist ein echter Entra-Connect-Konfigurationsschritt, nicht ein erneuter Download.

Offizielle Microsoft-Doku fuer diesen Wizard:

- Express installation: https://learn.microsoft.com/en-us/entra/identity/hybrid/connect/how-to-connect-install-express
- Custom installation: https://learn.microsoft.com/en-us/entra/identity/hybrid/connect/how-to-connect-install-custom

## Wiederanlauf / Resume

Das Skript ist teilweise idempotent:

- `[1/6]` ueberspringt nur, wenn beide VMs existieren.
- `[2/6]` ueberspringt, wenn AD DS installiert ist, prueft aber trotzdem AD-Bereitschaft.
- `[3/6]` ist idempotent: Testuser werden aktualisiert, fehlende werden ergaenzt, Client-Domain-Join wird nur bei Bedarf ausgefuehrt.
- `[4/6]` ueberspringt Download, wenn die MSI schon vorhanden ist.
- `[4/6]` erkennt "Produkt installiert, ADSync fehlt" und springt direkt zum Wizard-Checkpoint `[4d/4d]`.
- Mit `-SkipEntraConnect` endet das Skript nach dem lokalen Validierungsreport.

Wenn ein Schritt fehlschlaegt:

1. Nicht blind neu starten.
2. Erste rote Fehlermeldung sichern.
3. Status in Azure pruefen.
4. Erst dann Wiederlauf starten.

## Nuetzliche Pruefbefehle

Aktuellen Account pruefen:

```bash
az account show --query "{TenantId:tenantId, SubscriptionName:name, SubscriptionId:id, State:state, User:user.name}" -o table
```

Resource Group:

```bash
az group show -n "rg-hybrid-lab-<customerName>" -o table
```

VMs:

```bash
az vm list -g "rg-hybrid-lab-<customerName>" -o table
```

Bicep Deployment:

```bash
az deployment sub show --name "hybrid-lab-<customerName>" --query properties.provisioningState -o tsv
```

Alle Ressourcen:

```bash
az resource list -g "rg-hybrid-lab-<customerName>" -o table
```

## Teardown

Loeschen der gesamten Lab-Resource-Group:

```bash
pwsh ./teardown.ps1 -CustomerName "<customerName>"
```

Vorher sicherstellen:

- richtige Subscription aktiv
- richtiger `CustomerName`
- keine wichtigen Ressourcen in der RG

Direkt per Azure CLI:

```bash
az group delete --name "rg-hybrid-lab-<customerName>" --yes --no-wait
```

## Fehlerbilder

| Fehler | Bedeutung | Naechster Schritt |
|---|---|---|
| `ReadOnlyDisabledSubscription` | Subscription ist fuer Writes gesperrt | Portal/Subscription-Status pruefen |
| keine VMs nach RG-Deploy | Deployment frueher abgebrochen | Skript erneut starten, Bicep laeuft erneut |
| `3 Testuser bereits vorhanden` | altes Skript zaehlte Built-in-User | aktuelles Skript nutzt `OU=LabUsers` |
| `AD DS wurde nicht bereit` | DC/ADWS noch nicht stabil | warten, Status pruefen, erneut starten |
| `ADSync wurde ... nicht gefunden` | Entra Connect ist noch nicht konfiguriert | Skript in `[4d/4d]` weiterlaufen lassen und Wizard auf VM abschliessen |
| `Produkt installiert, aber ADSync-Dienst fehlt` | MSI installiert, Sync noch nicht initialisiert | VM per Portal/Bastion/RDP oeffnen und `AzureADConnect.exe` ausfuehren |
| `target machine is unreachable` / `168.63.129.16` | NSG blockt Azure-Plattform-RDP zur VM | NSG-Regel `AllowAzurePlatformRdpInbound` vor der RDP-Deny-Regel setzen |
| Entra-Rechte fehlen | Benutzer ist kein `Hybrid Identity Administrator` / `Global Administrator` | mit `-SkipEntraConnect` lokalen Teil fertigstellen oder Rolle zuweisen lassen |
| Graph-/CA-Aufruf scheitert | Azure-CLI-Login, Graph-Consent, CA-Rechte oder Lizenzproblem | `az login --tenant <tenantId>` pruefen oder mit `-SkipConditionalAccess` abschliessen |
| `CA Policy Fehler` | CA-Rechte oder Lizenzproblem | Graph-/CA-Rechte und Lizenzen pruefen oder mit `-SkipConditionalAccess` abschliessen |

## Sicherheitsregeln

- Keine Passwoerter committen.
- Keine Tenant-Secrets in Markdown schreiben.
- `secrets/` ist gitignored und enthaelt lokale Lab-Credentials.
- `reports/generated/` ist gitignored und enthaelt kunden-/labbezogene Reports.
- Parameterdateien koennen Kundennamen enthalten und sollten bewusst behandelt werden.
- Vor Loeschungen immer den Kunden-/RG-Namen laut bestaetigen lassen.
- Dieses Lab erzeugt Kosten, solange VMs laufen.
