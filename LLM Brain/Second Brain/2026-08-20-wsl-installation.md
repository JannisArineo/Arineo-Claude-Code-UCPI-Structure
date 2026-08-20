---
date: 2026-08-20
tags: [setup, wsl, onboarding]
---

# WSL installieren (Windows Subsystem for Linux)

WSL ermöglicht die Nutzung von Linux-Tools (Git, Node, Python, Claude Code) direkt unter Windows.

---

## Voraussetzungen

- Windows 10 (Build 19041+) oder Windows 11
- Adminrechte oder Zugang zum IT-Support für PowerShell-Genehmigungen

---

## Schritt 1 — Windows-Features freischalten

PowerShell **als Administrator** öffnen und ausführen:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Windows-Subsystem-Linux, VirtualMachinePlatform
```

Danach den PC **neu starten**.

---

## Schritt 2 — WSL installieren

Nach dem Neustart erneut PowerShell als Administrator öffnen:

```powershell
wsl --install
```

Dieser Befehl installiert WSL 2 und Ubuntu als Standard-Distribution.
Falls eine Admin-Genehmigung erforderlich ist: IT-Support kontaktieren.

---

## Schritt 3 — WSL starten und einrichten

WSL über das Startmenü öffnen (`Ubuntu` suchen) oder im Terminal:

```powershell
wsl
```

Beim ersten Start Benutzername und Passwort für Ubuntu festlegen.

---

## Schritt 4 — VS Code mit WSL verbinden

1. VS Code öffnen
2. **Ctrl+Shift+P** → `WSL: Connect to WSL` eingeben und auswählen
3. VS Code verbindet sich automatisch mit der WSL-Umgebung

Alternativ: In der linken unteren Ecke auf das grüne Symbol `><` klicken → `Connect to WSL`.

---

## Prüfen ob alles funktioniert

Im WSL-Terminal:

```bash
uname -a          # Zeigt Linux-Kernel-Version
git --version     # Git sollte verfügbar sein
node --version    # Node nach separater Installation
```

---

## Nächster Schritt

Weiter mit: **Einrichten VS & GIT.md**
