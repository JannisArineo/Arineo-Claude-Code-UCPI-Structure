# Workday SSO ueber Microsoft Entra ID

Baut die Entra-ID-Seite einer SAML-Foederation zwischen Microsoft Entra ID und Workday
auf. Ziel: Anmeldung an Workday laeuft ueber Entra ID (zentrale, komfortablere und besser
kontrollierbare Anmeldung), Workday bleibt Autoritaet ueber die eigentlichen
Berechtigungen.

Die Doku ist bewusst AI-neutral, analog zum Nachbarprojekt `shop-apotheke-hybrid-lab/`.

## Scope dieses Projekts

- **Entra-ID-Seite: scriptbar** (Azure CLI / Microsoft Graph, siehe `scripts/`).
- **Workday-Seite: nicht scriptbar** - Workday bietet fuer die SSO-Trust-Konfiguration
  (Trusted Identity Provider, Matching-Attribute) keine oeffentliche API. Das bleibt eine
  manuelle Admin-Task, siehe `docs/workday-manual-checklist.md`.

## Voraussetzungen

- Azure CLI (`az`) installiert und eingeloggt (`az login --use-device-code --tenant "<tenant-id>"`)
- `jq` installiert (JSON-Verarbeitung in den Skripten)
- Rolle "Application Administrator" (oder hoeher) im Ziel-Tenant
- Fuer den Workday-Teil: Zugriff auf einen Workday-Sandbox-Tenant mit Admin-Rechten

## Schnellstart fuer AI-Assistenten

Wenn ein Kunde/Benutzer sagt "Ich will das Workday-SSO-Setup starten" (oder aehnlich),
dann **nicht direkt ausfuehren**, sondern:

1. Diese README lesen, dann `params/generated/*.env` lesen. Nichts aus altem
   Chat-Kontext raten.
   - `params/examples/playground.env.example` ist nur ein Beispiel, kein Zieltenant.
   - Falls `generated/` leer ist, existiert noch keine echte Parameterdatei fuer diesen Lauf.
2. Pflichtfragen stellen: Tenant, Subscription, App-Anzeigename, ob die Werte aus dem
   Workday-Tenant-Setup (Entity ID, Reply URL, Matching-Attribut) schon vorliegen.
3. Parameterdatei aus den Antworten unter `params/generated/<date>-<customerName>.env`
   erstellen oder eine vorhandene passende Datei bestaetigen.
4. Der Benutzer fuehrt die Skripte selbst im Terminal aus (analog zum Hybrid Lab) - der
   Assistent bereitet die Parameterdatei und die fertigen Befehle vor.

## Projektstruktur

```text
scripts/00-instantiate-app.sh            Enterprise App aus Entra-ID-Galerie anlegen
scripts/01-configure-saml.sh             Identifier/Reply URL + SAML-Sign-on-Mode setzen
scripts/02-configure-claims-mapping.sh   NameID-Claim auf Workday-Matching-Attribut mappen
scripts/03-manage-signing-certificate.sh Signing-Zertifikat fuer Workday-Upload exportieren
scripts/04-assign-access.sh              Entra-ID-Gruppe der App zuweisen
scripts/lib/common.sh                    gemeinsame Helper (Parameter laden, Graph-Calls)
params/examples/*.env.example            lauffaehige Beispiel-Parameter ohne Secrets
params/generated/*.env                   lokale konkrete Parameter, gitignored
docs/workday-manual-checklist.md         manuelle Schritte auf der Workday-Seite
secrets/                                 exportierte Zertifikate, gitignored
```

## Ablauf

Parameterdatei vorbereiten:

```bash
cp params/examples/playground.env.example params/generated/2026-08-03-shopapotheke.env
# dann echte Werte eintragen
```

Reihenfolge der Skripte (jeweils aus `scripts/` heraus, mit Pfad zur Parameterdatei):

```bash
./00-instantiate-app.sh ../params/generated/2026-08-03-shopapotheke.env
```

Danach: Werte aus dem Workday-Tenant-Setup (`docs/workday-manual-checklist.md`, Schritt 1)
in die Parameterdatei eintragen (`WORKDAY_ENTITY_ID`, `WORKDAY_REPLY_URL`), dann:

```bash
./01-configure-saml.sh ../params/generated/2026-08-03-shopapotheke.env
./02-configure-claims-mapping.sh ../params/generated/2026-08-03-shopapotheke.env
./03-manage-signing-certificate.sh ../params/generated/2026-08-03-shopapotheke.env
./04-assign-access.sh ../params/generated/2026-08-03-shopapotheke.env
```

Danach die Zertifikatsdatei aus `secrets/` in Workday hochladen und die restlichen
Schritte aus `docs/workday-manual-checklist.md` abarbeiten.

## Bekannte Grenzen

- Die exakten Microsoft-Graph-Felder fuer SAML-Sign-on-Konfiguration und
  Claims-Mapping-Policies aendern sich gelegentlich mit Graph-API-Versionen - vor dem
  ersten echten Lauf gegen Microsoft Learn gegenchecken, falls ein Skript mit einem
  Graph-Fehler abbricht.
- `04-assign-access.sh` nutzt die Default Access Role (`appRoleId` = Nullen). Falls die
  App mehrere App-Rollen definiert, muss der Skriptaufruf um die passende Rollen-ID
  erweitert werden.
- Kein automatisches Zertifikat-Rollover - bewusst, weil ein Rollover die bestehende
  Trust-Beziehung sofort bricht und mit Workday abgestimmt sein muss.

## Sicherheitsregeln

- Keine Secrets/Zertifikate committen (`secrets/` und `params/generated/` sind gitignored).
- Keine Tenant-/Kunden-Zugangsdaten in Markdown schreiben.
- Vor jedem Lauf Tenant und Subscription gegen die Parameterdatei bestaetigen.
