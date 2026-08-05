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

- Resource Group, VNet, NSG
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
1. Pflichtfragen stellen: Kunde/Lab-Name, lokale AD-Domain, Tenant, Subscription, voller Hybrid-Modus oder `-SkipEntraConnect`, Anzahl Testuser, MFA/CA-Defaults behalten, Landing-Zone oder isoliertes Netz, Entra-Sync-Zieltenant, UPN-Suffix, VM-Downsizing nach Setup. Details siehe [AI-Startablauf fuer Kunden](#ai-startablauf-fuer-kunden).
2. Parameterdatei aus den Antworten unter `bicep/parameters/generated/<date>-<customerName>.json` erstellen oder eine vorhandene passende Datei bestaetigen. Zusammenfassung (Kunde, Domain, Tenant, Subscription, Modus, Resource Group) vor dem Start zeigen.
3. Azure-Login starten: `az login --use-device-code --tenant "<tenant-id>"`, danach `az account set --subscription "<subscription-id>"` und Account pruefen.
4. Der Benutzer fuehrt `deploy.ps1` immer selbst im Terminal aus. Der Assistent bereitet die Parameterdatei und den fertigen Befehl vor, fuehrt das Skript selbst aber nicht aus. Aufruf siehe [Deployment starten](#deployment-starten).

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
3. Welche Tenant ID oder Tenant Domain soll verwendet werden? (Das ist der ARM-Tenant,
   in dem die Azure-Ressourcen liegen - siehe Frage 8 fuer den Entra-Sync-Tenant.)
4. Welche Subscription ID oder Subscription Name soll verwendet werden?
5. Soll der komplette Hybrid-Teil mit Entra Connect/Sync/CA laufen oder erstmal nur der lokale Teil?
6. Wie viele Testuser? Standard ist 10.
7. Sollen MFA/Conditional-Access-Werte beim Standard bleiben?
   Standard: MFA fuer alle, Admin Session 4h, User Session 8h.
8. Gibt es beim Kunden schon eine bestehende Landing Zone (VNet/Subnets), in die die
   VMs reinsollen - oder soll das Skript ein eigenes, isoliertes Netz aufbauen?
   Bei Landing Zone zusaetzlich erfragen: Subnet-IDs (Server + Client), gewuenschte
   Resource-Group-/VM-Namenskonvention (`useExistingNetwork`, `existingSubnetId*`,
   `resourceGroupNameOverride`, `dcVmNameOverride`, `clientVmNameOverride`).
9. Soll Microsoft Entra Connect in DENSELBEN Tenant syncen wie die Azure-Ressourcen
   liegen (Regelfall), oder bewusst in einen ANDEREN Tenant (z.B. ein Test-/Playground-
   Tenant statt dem echten Kunden-Tenant, aus Sicherheits-/Entkopplungsgruenden)?
   Nur bei einem anderen Tenant: `entraTenantId` erfragen und eintragen.
10. Soll der Cloud-Login-Name (UPN) der Testuser von der internen AD-Domain abweichen,
    z.B. eine echte/verifizierte Domain statt der lokalen `.local`-Domain? Falls ja:
    `upnSuffix` erfragen (muss im Ziel-Tenant als verifizierte Custom Domain hinterlegt
    sein, sonst schlaegt die spaetere UPN-Vergabe fehl).
11. Sollen die VMs nach dem Setup automatisch auf eine guenstigere Groesse (z.B.
    Burstable B-Series) heruntergestuft werden, um laufende Kosten zu sparen? Falls ja:
    `vmSizeDcFinal`/`vmSizeClientFinal` erfragen (Downtime von 1-2 Min pro VM beim Resize).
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
- Fragen 8-11 sind optional/situativ - nicht jeder Kunde braucht Landing-Zone-Modus,
  Tenant-Entkopplung, abweichenden UPN-Suffix oder VM-Downsizing. Nur nachfragen, wenn
  der Kunde eine bestehende Netzwerk-/Tenant-Struktur hat oder explizit danach fragt;
  sonst gelten die einfachen Defaults (eigenes isoliertes Netz, gleicher Tenant, kein
  UPN-Suffix, keine Downsize-Stufe).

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
Kunde:              <customerName>
Lokale Domain:      <domainName>
NetBIOS:            <domainNetbios>
ARM-Tenant:         <tenant-id-or-domain>
Subscription:       <subscription-id-or-name>
Modus:              Vollstaendig oder -SkipEntraConnect
Resource Group:     rg-hybrid-lab-<customerName>  (oder Override bei Landing-Zone-Modus)
Entra-Sync-Tenant:  gleich wie ARM-Tenant  (oder abweichend, falls entraTenantId gesetzt)
UPN-Suffix:         gleich wie domainName  (oder abweichend, falls upnSuffix gesetzt)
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

### 4. Skript wird vom Benutzer selbst ausgefuehrt

Der Assistent fuehrt `deploy.ps1` (und die Teardown-Skripte) nicht selbst aus. Er
bereitet die Parameterdatei vor und gibt den fertigen, copy-paste-baren Befehl aus:

```text
Ich habe die Parameterdatei fuer dich vorbereitet. Fuehre bitte folgenden Befehl selbst
in deinem Terminal aus, dann siehst du alle Ausgaben live:
```

Waehrend des Laufs kann der Benutzer Ausgaben/Fehler in den Chat kopieren, damit der
Assistent sie einordnet - der Assistent startet dabei aber selbst kein Skript.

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

Der Assistent fuehrt `deploy.ps1` nicht selbst aus - der Benutzer laesst es in seinem
eigenen Terminal laufen und kopiert bei Bedarf Ausgaben in den Chat. Der Assistent:

- ordnet vom Benutzer gemeldete Fehler und Checkpoints ein,
- erklaert die erste echte Fehlermeldung,
- fuehrt keine Loeschung selbst aus, sondern bereitet nur den Befehl fuer den Benutzer vor,
- weist bei Entra Connect auf benoetigte Rollen hin,
- empfiehlt `-SkipEntraConnect`, wenn Entra-Rechte fehlen.

## Aktueller Beispiel-Kontext

Der bisher verwendete Playground-Kontext war:

```text
Tenant Domain:   arineoplayground.onmicrosoft.com
Tenant ID:       d8109a21-3fa5-48ec-a491-08a5d54ef445
Subscription:    UCPI_Testsubsription
Subscription ID: f2acec2a-69b8-4c63-9224-b98bcd390f62
```

Das ist ein Beispiel/Arbeitskontext. Fuer einen echten Kunden immer neu bestaetigen.

## Projektstruktur

```text
deploy.ps1                         Hauptablauf
teardown-resourcegroup.ps1         Loescht die Azure-Ressourcen (RG, VMs, Disks, NICs)
teardown-entra-users.ps1           Loescht synced Entra-Objekte (User, Gruppen, CA-Policies)
bicep/main.bicep                   Subscription-Level Deployment
bicep/modules/*.bicep              VNet, NSG, VMs
bicep/parameters/template.json     Parameter-Vorlage
bicep/parameters/examples/*.json   lauffaehige Beispiel-Szenarien ohne Secrets
bicep/parameters/generated/*.json  lokale konkrete Szenarien, gitignored
scripts/02-create-testusers.ps1    legt Lab-Testuser in OU=LabUsers an
scripts/05-configure-ca.ps1        Conditional Access via Microsoft Graph
scripts/06-ensure-local-ad-testusers.ps1 setzt lokale Testuser idempotent
scripts/07-ensure-domain-join-account.ps1 erstellt Domain-Join-Konto
scripts/08-configure-client-domain.ps1 setzt Client-DNS und Domain Join
scripts/09-test-client-domain-login.ps1 prueft lokalen Testuser-Login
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
    "vmSizeDc": { "value": "Standard_B2ms" },
    "vmSizeClient": { "value": "Standard_B2ms" },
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

### Optionale Felder (nur bei Bedarf, siehe Pflichtfragen 8-11)

Alle unten stehenden Felder haben Fallbacks im Skript - fehlen sie in der Parameterdatei,
verhaelt sich das Lab wie ohne diesen Abschnitt (eigenes isoliertes Netz, gleicher Tenant
fuer ARM und Entra-Sync, kein abweichender UPN-Suffix, keine VM-Downsize-Stufe).

```json
{
  "parameters": {
    "upnSuffix": { "value": "kunde-verifiziert.de" },
    "entraTenantId": { "value": "<playground-oder-anderer-sync-ziel-tenant-guid>" },
    "vmSizeDcFinal": { "value": "Standard_B2as_v2" },
    "vmSizeClientFinal": { "value": "Standard_B2as_v2" },

    "useExistingNetwork": { "value": true },
    "existingSubnetIdServer": { "value": "/subscriptions/.../subnets/snet-server" },
    "existingSubnetIdClient": { "value": "/subscriptions/.../subnets/snet-clients" },
    "resourceGroupNameOverride": { "value": "eigene-rg-namenskonvention" },
    "dcVmNameOverride": { "value": "eigene-dc-vm-namenskonvention" },
    "clientVmNameOverride": { "value": "eigene-client-vm-namenskonvention" }
  }
}
```

- `upnSuffix`: echter/verifizierter Cloud-Login-Name der Testuser statt der lokalen
  `.local`-Domain. Muss im Ziel-Tenant als verifizierte Custom Domain hinterlegt sein.
- `entraTenantId`: nur setzen, wenn Entra Connect in einen ANDEREN Tenant syncen soll
  als die Azure-Ressourcen liegen (`-TenantId`). Das Skript wechselt vor `[6/6]`
  automatisch per `az login --tenant` in diesen Tenant.
- `vmSizeDcFinal`/`vmSizeClientFinal`: Ziel-VM-Groesse nach dem Setup (Schritt `[5b/6]`,
  Stop → Resize → Start). Ohne diese Felder bleibt die Install-Groesse (`vmSizeDc`/
  `vmSizeClient`) dauerhaft bestehen.
- `useExistingNetwork` + `existingSubnetId*` + `*NameOverride`: Landing-Zone-Modus fuer
  Kunden mit bestehendem VNet/eigener Namenskonvention statt einem eigenen, isolierten
  Lab-Netz.

## Deployment starten

Aus dem Projektordner, mit der passenden Parameterdatei:

```bash
pwsh ./deploy.ps1 \
  -ParametersFile "./bicep/parameters/generated/<date>-<customerName>.json" \
  -TenantId "<tenant-id>" \
  -SubscriptionId "<subscription-id>"
```

In bash wird `\` fuer Zeilenfortsetzung verwendet. PowerShell-Backticks funktionieren in bash nicht.

**Achtung bei Ausfuehrung direkt in PowerShell (nicht bash):** `\` ist dort KEINE
Zeilenfortsetzung. Wird der obige Befehl 1:1 mit `\` in einer PowerShell-Konsole eingegeben,
bricht die Zeile nach dem `\` ab und `-TenantId`/`-SubscriptionId` erreichen `deploy.ps1` nie -
das Skript fragt dann trotz vollstaendigem Befehl per `Read-Host` interaktiv nach Tenant ID und
Subscription ID (siehe `deploy.ps1`, Zeilen 821-822). In PowerShell entweder alles in einer Zeile
schreiben oder Backtick statt Backslash verwenden:

```powershell
pwsh ./deploy.ps1 `
  -ParametersFile "./bicep/parameters/generated/<date>-<customerName>.json" `
  -TenantId "<tenant-id>" `
  -SubscriptionId "<subscription-id>"
```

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

Vor Schritt `[1/6]` zeigt das Skript eine Zusammenfassung (Tenant ID, Subscription,
Kunde, Domain, Resource Group) und verlangt, dass der exakte Kundenname erneut
eingetippt wird. Nur bei exakter Uebereinstimmung geht es weiter - das ist der
Tippfehler-/Falscher-Tenant-Schutz vor jedem Lauf, insbesondere gegen echte
Produktiv-Tenants.

```text
[1/6] Bicep Infrastruktur
      Deployt Resource Group, Netzwerk, DC-VM und Client-VM.
      Zeigt regelmaessige Statuszeilen mit Laufzeit und Azure-State.
      Wird nur uebersprungen, wenn Resource Group und beide VMs existieren.

[2/6] Domain Controller
      Installiert AD DS und promoted die DC-VM.
      Forest-/Domain-Functional-Level wird explizit auf Win2012R2 gesetzt
      (Install-ADDSForest -ForestMode Win2012R2 -DomainMode Win2012R2).
      Das ist nur auf Windows Server 2022 als DC-Betriebssystem unterstuetzt
      (aktuell in vm-dc.bicep als Image hinterlegt).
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

[4/0] Preflight (Teil von [4/6], nur wenn -SkipEntraConnect nicht gesetzt ist)
      Prueft per Microsoft Graph, ob im Tenant bereits synced User aus einer
      ANDEREN AD-Domain existieren (onPremisesDistinguishedName ohne den DC-Suffix
      der eigenen Lab-Domain). Das deutet auf eine bestehende, moeglicherweise
      produktive Hybrid-Identity-Konfiguration hin - ein zweiter Entra-Connect-
      Server aus diesem Lab koennte diese gefaehrden. Kann aber auch nur Restmuell
      aus frueheren Lab-Laeufen sein (z.B. im Playground-Tenant).
      Das Skript zeigt die gefundenen Fremd-Domain(s) und fragt per y/n nach, ob
      trotzdem fortgefahren werden soll. Nur bei "y" geht [4/6] weiter, jede
      andere Eingabe bricht ab.
      Wird komplett uebersprungen, wenn entraTenantId gesetzt ist und vom ARM-Tenant
      abweicht - die az-Session steckt an dieser Stelle noch im ARM-Tenant, eine
      Pruefung wuerde also den falschen Tenant abfragen.

[4/6] Entra Connect
      Prueft ADSync.
      Laedt MSI per BITS herunter, mit sichtbaren Statuszeilen.
      Fuehrt MSI mit Log aus: C:\Temp\AzureADConnect-install.log
      Wenn das Produkt installiert ist, aber ADSync fehlt, fuehrt [4d/4d]
      durch die manuelle Wizard-Konfiguration auf der VM.

[5/6] Full Sync
      Startet nur, wenn ADSync wirklich bereit ist.

[5b/6] VM-Groessen anpassen (optional)
      Nur relevant, wenn vmSizeDcFinal/vmSizeClientFinal gesetzt sind und von der
      Install-Groesse abweichen. Fuer jede betroffene VM: Stop (deallocate) -> Resize
      -> Start. Kurze Downtime (1-2 Min pro VM). Ohne diese Felder wird der Schritt
      komplett uebersprungen - keine Aenderung, keine Downtime.

[6/6] Conditional Access
      Bevor CA-Policies angelegt werden, prueft das Skript zuerst, ob die aktuelle
      az-Session im richtigen Tenant steckt: stimmt sie nicht mit entraTenantId
      ueberein, stoesst das Skript automatisch "az login --tenant <entraTenantId>" an
      (interaktiver Login, Browser/Device-Code).
      Danach Security-Defaults-Check: sind Security Defaults im Ziel-Tenant aktiv,
      blockieren sie jede CA-Policy-Erstellung (Microsoft Entra erlaubt beides nicht
      gleichzeitig). Das Skript deaktiviert das NICHT automatisch (Basisschutz fuer
      den ganzen Tenant, nicht nur die Lab-User) - es zeigt eine Anleitung zum
      manuellen Deaktivieren im Entra Admin Center und prueft danach per Enter erneut.
      Erst wenn beides passt, erstellt es Policies ueber Microsoft Graph via Azure
      CLI / az rest. Benoetigt keine Microsoft.Graph PowerShell-Module.
      Kann mit -SkipConditionalAccess uebersprungen werden.
      Laeuft nicht automatisch: das Skript fragt vor der Konfiguration im Terminal
      per y/n nach ("Conditional Access jetzt konfigurieren?"). Nur bei "y" werden
      die Policies angelegt, jede andere Eingabe ueberspringt den Schritt.

      Erstellt zwei Gruppen und zwei Session-Policies:
      - LAB-Users-<customerName>:  alle per Sync erstellten Lab-Testuser,
        Session-Policy mit userSessionHours (Default 8h).
      - LAB-Admins-<customerName>: EIN Lab-Testuser als Admin-Test-Persona
        (KEINE echte Entra-Rolle wie Global Administrator!), Session-Policy
        mit adminSessionHours (Default 4h).
      Dazu optional (mfaForAll) eine MFA-Policy fuer LAB-Users.
      Alle Policies sind ausschliesslich auf diese beiden Lab-Gruppen gescoped -
      nie auf "All Users" oder echte Tenant-Rollen (siehe Guardrail-Kommentar
      in scripts/05-configure-ca.ps1 zum Vorfall vom 06.07.2026).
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

Diese Teardown-Skripte fuehrt der Benutzer immer selbst im eigenen Terminal aus. Der
Assistent fuehrt sie nicht selbst aus - er bereitet nur den passenden Befehl mit den
richtigen Werten (`CustomerName`, `SubscriptionId`, ggf. Tenant) vor und laesst sich vom
Kundennamen explizit bestaetigen, bevor er den Befehl ausgibt.

Zwei getrennte Scripts, weil ARM-Tenant (Azure-Ressourcen) und Entra-Sync-Tenant
unterschiedlich sein koennen (siehe `entraTenantId`):

**1. Azure-Ressourcen loeschen** (VMs, Disks, NICs, Resource Group) - laeuft NUR gegen ARM,
ruehrt Entra ID/Graph nicht an:

```bash
pwsh ./teardown-resourcegroup.ps1 -CustomerName "<customerName>" -SubscriptionId "<subscription-id>"
```

**2. Synced Entra-Objekte loeschen** (User, Gruppen, CA-Policies) - laeuft NUR gegen den
Tenant, in dem die aktuelle `az`-Session eingeloggt ist. Bei entkoppeltem Sync
(`entraTenantId` gesetzt) vorher in den RICHTIGEN Tenant wechseln:

```bash
az login --tenant "<entra-sync-tenant-id>"
pwsh ./teardown-entra-users.ps1 -CustomerName "<customerName>"
```

Vorher sicherstellen:

- richtige Subscription/richtiger Tenant aktiv (fuer das jeweilige Script)
- richtiger `CustomerName`
- keine wichtigen Ressourcen/Identitaeten betroffen

Direkt per Azure CLI (nur Ressourcen, kein Entra-Cleanup):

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
| `OperationNotAllowed ... resource disk to non-resource disk` bei `[5b/6]` | `vmSizeDcFinal`/`vmSizeClientFinal` gehoert zur Bv2-Familie (`Basv2`/`Bpsv2`), die keine lokale Resource-/Temp-Disk hat - Wechsel von einer Groesse MIT Resource-Disk (z.B. `Dsv3`) dorthin ist per Resize nie erlaubt, auch nicht deallokiert. | Zielgroesse auf eine B-Series MIT Resource-Disk setzen (z.B. `Standard_B2ms`/`Standard_B2s`) oder `vmSizeDcFinal`/`vmSizeClientFinal` weglassen, um `[5b/6]` zu skippen. VM danach mit `az vm start` wieder hochfahren, falls sie durch den fehlgeschlagenen Versuch deallokiert blieb. |

## Sicherheitsregeln

- Keine Passwoerter committen.
- Keine Tenant-Secrets in Markdown schreiben.
- `secrets/` ist gitignored und enthaelt lokale Lab-Credentials.
- `reports/generated/` ist gitignored und enthaelt kunden-/labbezogene Reports.
- Parameterdateien koennen Kundennamen enthalten und sollten bewusst behandelt werden.
- Vor Loeschungen immer den Kunden-/RG-Namen laut bestaetigen lassen.
- Dieses Lab erzeugt Kosten, solange VMs laufen.
