## Skript-Entwicklungsregeln

Diese Regeln gelten für alle Skripte die im Rahmen von UCPI-Projekten erstellt werden,
unabhängig von Sprache (PowerShell, Bash, Python etc.) und Einsatzbereich.

---

### Fortschrittsanzeige (Pflicht)

Jedes Skript das mehrere Schritte oder länger laufende Operationen enthält **muss** dem
Benutzer sichtbaren Fortschritt anzeigen.

**Konkrete Anforderungen:**

- **Ladebalken oder Schrittanzeige** bei jedem Hauptschritt, z.B.:
  ```
  [1/6] Bicep Infrastruktur deployen...
  [2/6] Domain Controller konfigurieren...
  ```

- **Jeden Teilschritt einzeln benennen** – Download, Installation, Konfiguration sind separate
  Schritte und müssen einzeln ausgewiesen werden. Nicht mehrere Aktionen unter einem Punkt zusammenfassen:
  ```
  [4a/6] Entra Connect herunterladen (1.2 GB)...
  [4b/6] Entra Connect installieren...
  [4c/6] Entra Connect konfigurieren...
  ```
  Nicht: `[4/6] Entra Connect installieren...` (zu allgemein)

- **Zeitschätzung** wo sinnvoll, z.B.:
  ```
  DC-Promotion läuft (~15 Min, VM startet danach neu)...
  ```

- **Abschlussbestätigung** nach jedem Schritt:
  ```
  ✓ Entra Connect installiert.
  ```

**Verboten:**
- Skripte die minutenlang ohne jede Ausgabe laufen
- Generische Meldungen die nicht sagen was gerade passiert (z.B. nur "Bitte warten...")

---

### Fehlerausgabe

- Fehler müssen klar beschrieben sein – nicht nur den Fehlercode, sondern auch was es bedeutet
  und was der Benutzer tun kann
- Bei bekannten Fehlern (Quota, Auth, fehlende Abhängigkeiten) direkt die Lösung mitausgeben

---

### Checkpoint-Logik (Pflicht bei mehrstufigen Deployments)

Skripte die mehrere Schritte ausführen **müssen** vor jedem Schritt prüfen ob er bereits
erledigt wurde. Abgebrochene oder fehlgeschlagene Läufe können so ohne Neustart von vorne
an der richtigen Stelle fortgesetzt werden.

**Konkrete Anforderungen:**

- Vor jedem Schritt prüfen ob der Zielzustand bereits existiert:
  ```powershell
  # Beispiel: Bicep überspringen wenn Resource Group schon existiert
  if (az group exists --name $resourceGroupName) {
      Write-Host "[1/6] Resource Group existiert bereits – Schritt übersprungen." -ForegroundColor Gray
  } else {
      Write-Host "[1/6] Bicep Infrastruktur deployen..."
      # ... deployment code
  }
  ```

- Typische Checkpoints bei Azure-Deployments:
  | Schritt | Prüfbedingung |
  |---|---|
  | Resource Group / Bicep | Resource Group existiert bereits |
  | DC-Promotion | AD DS Rolle ist bereits installiert |
  | Testuser anlegen | User existieren bereits im AD |
  | Entra Connect | Dienst `ADSync` läuft bereits |
  | CA Policies | Policy mit gleichem Namen existiert bereits |

- Übersprungene Schritte müssen klar als solche markiert werden (z.B. grau oder mit Hinweis)

**Warum:** Ein Deployment das 60 Minuten läuft und bei Schritt 4 fehlschlägt darf nicht
erfordern dass alles von vorne gestartet wird. Checkpoint-Logik spart Zeit und verhindert
unnötige Kosten durch doppelte Ressourcenerstellung.

---

### Allgemeine Qualitätsregeln

- Vor destruktiven Aktionen (Löschen, Überschreiben) immer eine Bestätigung einholen
- Keine Secrets oder Passwörter in Ausgaben, Logs oder Fehlermeldungen
- Passwörter nur als `SecureString` übergeben, nie als Plaintext-Parameter
