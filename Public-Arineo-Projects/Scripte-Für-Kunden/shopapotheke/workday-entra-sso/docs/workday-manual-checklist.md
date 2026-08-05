# Workday-Seite: manuelle Checkliste

Workday bietet fuer die SSO-Trust-Konfiguration bewusst keine oeffentliche API - das ist
eine Klick-Task im Workday-Tenant, kein automatisierbarer API-Call. Diese Checkliste
fuehrt jemand mit Workday-Admin-Rechten manuell durch, nachdem die Entra-ID-Seite
(scripts/00 bis scripts/04) einmal durchgelaufen ist.

## Voraussetzung

Aus der Entra-ID-Seite liegen vor (Ausgabe von `00-instantiate-app.sh` bzw. Entra Admin
Center > Enterprise Applications > <App> > Single sign-on):

- [ ] Login URL (Entra ID SSO-Endpoint)
- [ ] Entra ID Entity ID / Issuer
- [ ] Signing-Zertifikat (`secrets/*-signing-cert.cer`, aus `03-manage-signing-certificate.sh`)

## Schritte in Workday

1. **Trusted Identity Provider anlegen**
   Workday-Task: "Manage Trusted Identity Providers" (bzw. Nachfolge-Task je Workday-Version).
   - [ ] Entra ID SSO-Endpoint (Login URL) eintragen
   - [ ] Entra ID Entity ID eintragen
   - [ ] Signing-Zertifikat hochladen

2. **Matching-Attribut festlegen**
   - [ ] Mit Workday-Admin klaeren, welches Attribut Workday zur Account-Zuordnung nutzt
         (meist `userPrincipalName`/E-Mail oder eine interne Employee-ID)
   - [ ] Muss exakt zu `SAML_NAMEID_ATTRIBUTE` in der Parameterdatei passen, sonst
         schlaegt jede Anmeldung mit "kein passender Account" fehl

3. **Account-Provisioning-Regel prüfen**
   - [ ] Sicherstellen, dass KEIN Auto-Create von Workday-Accounts über SSO aktiv ist -
         Accounts muessen vorher ueber den normalen HR-Prozess existieren

4. **Login-Policy setzen**
   - [ ] Festlegen: SSO erzwingen oder Fallback auf native Workday-Anmeldung erlauben
   - [ ] Mindestens 1-2 Break-Glass-Accounts definieren, die NICHT ueber SSO laufen
         (Absicherung falls Entra ID mal nicht erreichbar ist)

5. **Test im Sandbox-Tenant**
   - [ ] Login mit 1-2 Piloten-Usern
   - [ ] Fehlerfall pruefen: User ohne passendes Matching-Attribut
   - [ ] Fehlerfall pruefen: abgelaufene/ungueltige Session

## Offene Punkte (Stand: siehe Projektnotizen)

- Konkreter Workday-Tenant/Sandbox-Zugang noch nicht bestaetigt.
- Matching-Attribut noch nicht mit Workday-Admin abgestimmt.
