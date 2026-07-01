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

### Allgemeine Qualitätsregeln

- Skripte müssen idempotent sein wo möglich – mehrfaches Ausführen darf keinen Schaden anrichten
- Vor destruktiven Aktionen (Löschen, Überschreiben) immer eine Bestätigung einholen
- Keine Secrets oder Passwörter in Ausgaben, Logs oder Fehlermeldungen
- Passwörter nur als `SecureString` übergeben, nie als Plaintext-Parameter
