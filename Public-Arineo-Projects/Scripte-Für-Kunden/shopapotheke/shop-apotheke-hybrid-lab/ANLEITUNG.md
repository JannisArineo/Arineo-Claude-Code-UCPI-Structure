# Anleitung: Hybrid Identity Lab mit Claude Code aufsetzen

Diese Anleitung richtet sich an einen Kunden/Benutzer, der noch nie mit diesem Projekt
gearbeitet hat. Sie beschreibt genau, was beim Chatten mit dem AI-Assistenten passiert,
welche Fragen kommen, was am Ende in Azure entsteht und wie man es wieder abbaut.


## Was ist das ueberhaupt?

Ein Skript, das automatisch eine kleine, isolierte Testumgebung in Azure baut, um
**Hybrid Identity** auszuprobieren oder zu validieren - also die Kombination aus:

- einem klassischen, lokalen Windows-Active-Directory (wie eine Firma es on-prem hat)
- und dessen Anbindung an die Microsoft-Cloud (Microsoft Entra ID, ehemals Azure AD)
  ueber **Microsoft Entra Connect** (die Sync-Software, die On-Prem-User in die Cloud
  spiegelt)

Am Ende hast du zwei virtuelle Maschinen in Azure (einen Domain Controller und einen
Windows-11-Client), eine funktionierende AD-Domaene mit Testusern, und optional
Cloud-Identitaeten samt Login-Regeln (Conditional Access, MFA).

## Schritt 1: Chat mit dem AI-Assistenten starten
ö
Einfach schreiben, was du willst, z.B.:

```text
Ich will das Hybrid Lab starten.
```

Der Assistent liest daraufhin selbst die Projekt-Dokumentation (`README.md`) und
beginnt, dir Fragen zu stellen. Du musst dafuer nichts vorbereiten.

## Schritt 2: Die Fragen beantworten

Der Assistent fragt zuerst die **Basis-Fragen**, die für jedes Lab gebraucht werden:

1. **Kunde/Lab-Name** - ein kurzer, eindeutiger Name ohne Leerzeichen (z.B. `kunde-test`).
   Wird ueberall als Namensbestandteil verwendet (Resource Group, VMs, Dateien).
2. **Lokale AD-Domain** - z.B. `kunde.local`. Das ist der interne Domaenenname, den nur
   die Lab-Umgebung selbst kennt (nicht im Internet aufloesbar).
3. **Tenant ID** - die Azure-/Microsoft-Entra-Umgebung, in der die Azure-Ressourcen
   entstehen sollen. Wenn du sie nicht kennst, hilft der Assistent beim Nachschauen
   (`az account show`).
4. **Subscription ID** - die konkrete Azure-Subscription (Abrechnungseinheit), in der
   die VMs laufen.
5. **Voller Hybrid-Modus oder nur lokal?** - "voll" heisst inklusive Cloud-Sync und
   Conditional Access. "Nur lokal" baut nur AD + Testuser + Client, ohne Cloud-Teil
   (z.B. wenn du noch keine Entra-Admin-Rechte hast).
6. **Anzahl Testuser** - Standard sind 10, bekommen zufaellig gewuerfelte Fantasie-Namen
   (bewusst comedy-artig, damit sofort klar ist: Fake-User, keine echten Personen).
7. **MFA/Conditional-Access-Defaults behalten?** - Standard: MFA fuer alle Testuser,
   Admin-Sitzung laeuft nach 4h ab, normale User-Sitzung nach 8h.

Danach fragt der Assistent **optionale Zusatzfragen**,

8. **Gibt es schon ein bestehendes Netzwerk (Landing Zone)?** - Nur relevant, wenn dein
   Unternehmen schon eine feste Azure-Netzwerkstruktur hat, in die die Lab-VMs
   reinsollen, statt dass das Skript sein eigenes, isoliertes Netz baut.
9. **Soll die Cloud-Anbindung in einen ANDEREN Tenant laufen** als die Azure-Ressourcen?
   - Nur relevant, wenn ihr aus Sicherheitsgruenden die Cloud-Identitaeten in einen
   separaten Test-/Playground-Tenant syncen wollt statt in den echten Firmen-Tenant.
10. **Soll der Cloud-Login-Name der Testuser von der internen Domaene abweichen?** - Nur
    relevant, wenn du eine echte, verifizierte Domain (z.B. `firma.de`) statt der
    internen `.local`-Domain als Login-Namen willst.
11. **Sollen die VMs nach dem Aufbau automatisch verkleinert werden, um Kosten zu
    sparen?** - Optional, spart laufende Kosten, kostet dafuer einen kurzen Neustart
    der VMs am Ende.

**Wichtig:** Passwoerter werden NIE im Chat abgefragt. Die fragt ausschliesslich das
Skript selbst, direkt im Terminal, versteckt (SecureString) - sie landen nirgends im
Chatverlauf oder in einer Datei im Klartext.

## Schritt 3: Zusammenfassung pruefen

Bevor irgendetwas gebaut wird, zeigt der Assistent eine Zusammenfassung, z.B.:

```text
Kunde:              kunde-test
Lokale Domain:      kunde-test.local
NetBIOS:            KUNDETEST
ARM-Tenant:         <tenant-id>
Subscription:       <subscription-id>
Modus:              Vollstaendig
Resource Group:     rg-hybrid-lab-kunde-test
Entra-Sync-Tenant:  gleich wie ARM-Tenant
UPN-Suffix:         gleich wie domainName
```

Hier nochmal genau pruefen, ob Kunde/Tenant/Subscription stimmen - danach werden echte
Azure-Ressourcen erstellt (und damit auch Kosten faellig).

## Schritt 4: Azure-Anmeldung

Der Assistent bietet an, die Anmeldung fuer dich zu starten:

```bash
az login --use-device-code --tenant "<tenant-id>"
```

Du bekommst einen Code angezeigt, gehst zu `microsoft.com/devicelogin`, gibst den Code
ein und meldest dich mit deinem Azure-Account an. Danach ist die Session aktiv.

## Schritt 5: Skript selbst starten

Der Assistent fuehrt `deploy.ps1` nicht selbst aus. Er bereitet die Parameterdatei vor
und gibt dir den fertigen, copy-paste-baren Befehl. Du startest ihn selbst in deinem
Terminal und siehst alle Ausgaben live. Fehlermeldungen kannst du bei Bedarf in den Chat
kopieren, damit der Assistent sie einordnet.

## Was waehrend des Laufs passiert

Das Skript arbeitet sich durch mehrere Schritte, die im Terminal/Chat mit `[x/6]`
durchnummeriert sind:

1. **Infrastruktur** - Resource Group, Netzwerk, zwei VMs (Domain Controller + Windows-
   11-Client) werden in Azure erstellt. Dauert typischerweise 5-10 Minuten.
2. **Domain Controller** - die erste VM wird zum Active-Directory-Server "befoerdert"
   (Forest-Aufbau). Die VM startet dabei einmal automatisch neu.
3. **Lokales AD + Testuser** - die Testuser werden im AD angelegt, die Client-VM tritt
   der Domaene bei, ein Testlogin wird automatisch geprueft.
4. **Entra Connect** (nur im vollen Modus) - die Cloud-Sync-Software wird auf dem Domain
   Controller installiert und eingerichtet. Falls hier ein manueller Schritt noetig ist
   (ein Einrichtungs-Assistent auf der VM), sagt dir das Skript genau, was zu tun ist.
5. **Sync** - die On-Prem-User werden einmal komplett in die Cloud gespiegelt.
6. **(optional) VM-Verkleinerung** - falls gewuenscht, werden die VMs kurz gestoppt, auf
   eine guenstigere Groesse umgestellt und wieder gestartet.
7. **Conditional Access** (nur im vollen Modus, nur nach expliziter Bestaetigung) - Login-
   Regeln (MFA, Sitzungsdauer) werden fuer die Lab-Testuser in der Cloud angelegt - NIE
   fuer echte, bestehende User im Tenant, nur fuer die frisch erstellten Lab-Accounts.

Am Ende bekommst du eine Zusammenfassung mit VM-Namen, IP-Adressen und wo die
Testuser-Zugangsdaten lokal abgelegt wurden.

## Was am Ende konkret existiert

- Eine Resource Group in Azure mit zwei VMs (Domain Controller, Windows-11-Client)
- Eine funktionierende AD-Domaene mit den gewuenschten Testusern
- Zugangsdaten lokal unter `secrets/` auf dem Rechner, auf dem das Skript lief (nicht
  in Git, nicht im Chatverlauf)
- Ein Validierungsreport unter `reports/generated/`
- (im vollen Modus) Cloud-Identitaeten der Testuser im Ziel-Tenant + Login-Regeln

## Wie man wieder aufraeumt

Wenn das Lab nicht mehr gebraucht wird, raeumt man in zwei Schritten auf (weil Azure-
Ressourcen und Cloud-Identitaeten technisch getrennt sind):

1. **Azure-Ressourcen loeschen** (VMs, Disks, Resource Group) - stoppt sofort alle
   laufenden Kosten.
2. **Cloud-Identitaeten loeschen** (falls voller Modus genutzt wurde) - entfernt die
   Testuser/Gruppen/Login-Regeln wieder aus dem Ziel-Tenant.

Der Assistent fuehrt die Teardown-Skripte nicht selbst aus. Er bereitet nur den
passenden Befehl vor und laesst sich den Kundennamen explizit bestaetigen, bevor er ihn
ausgibt - du startest ihn dann selbst im Terminal. Das Skript selbst fragt beim Start
zusaetzlich noch einmal nach exakter Eingabe des Kundennamens, bevor wirklich etwas
geloescht wird.

## Haeufige Fragen

**Kostet das was?**
Ja, solange die VMs laufen. Deshalb lieber zeitnah aufraeumen, wenn das Lab nicht mehr
gebraucht wird, und/oder die VM-Verkleinerungsoption nutzen.

**Kann ich das Skript unterbrechen und spaeter weitermachen?**
Ja, groesstenteils. Es prueft bei jedem Neustart, was schon erledigt ist, und macht nur
bei den fehlenden Schritten weiter.

**Was, wenn ich keine Cloud-Admin-Rechte habe?**
Dann einfach beim Assistenten "nur lokal" sagen (`-SkipEntraConnect`) - dann bekommst du
trotzdem eine funktionierende lokale AD-Testumgebung, nur ohne Cloud-Teil.

**Sehe ich irgendwo Passwoerter im Chat?**
Nein, nie. Die werden ausschliesslich direkt im Terminal per verstecktem Eingabefeld
abgefragt.
