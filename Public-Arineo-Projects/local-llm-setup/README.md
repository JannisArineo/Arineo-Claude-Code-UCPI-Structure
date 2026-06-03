# Local LLM Setup — Arineo

Lokales LLM in VS Code, ähnlich wie Claude Code — ohne Cloud, ohne API-Kosten.

## Stack

| Komponente | Zweck |
|---|---|
| [Ollama](https://ollama.com) | Lokaler Modell-Server |
| Qwen2.5-Coder 32B | Chat, Agent, Datei-Editing |
| Qwen2.5-Coder 7B | Autocomplete (schnell) |
| [Continue.dev](https://continue.dev) | VS Code Integration |

## Voraussetzungen

- Linux / WSL2
- NVIDIA GPU mit mindestens 20 GB VRAM (für 32B Q4)
- Node.js, VS Code

## Setup (ein Befehl, braucht sudo für Ollama)

```bash
bash setup.sh
```

Das Skript:
1. Installiert Ollama
2. Pullt Qwen2.5-Coder 32B (~20 GB) und 7B (~5 GB)
3. Installiert Continue.dev in VS Code
4. Schreibt die Continue.dev-Konfiguration

## Bedienung in VS Code

| Shortcut | Funktion |
|---|---|
| `Ctrl+L` | Chat öffnen |
| `Ctrl+I` | Inline-Edit (wie Cmd+K) |
| `Ctrl+Shift+L` | Code markieren + zum Chat schicken |
| `@codebase` | Im Chat: gesamte Codebase als Kontext |
| `@file` | Im Chat: einzelne Datei als Kontext |

## Ollama manuell starten (WSL)

In WSL startet Ollama nicht automatisch. Einmalig pro Terminal-Session:

```bash
ollama serve &
```

Oder als Alias in `~/.bashrc`:

```bash
alias ollama-start='ollama serve &>/dev/null &'
```

## Modelle wechseln

```bash
# Weitere Modelle ausprobieren
ollama pull llama3.1:70b        # Gut für allgemeine Fragen
ollama pull deepseek-coder-v2   # Alternative zu Qwen für Code

# Laufende Modelle anzeigen
ollama ps

# Alle installierten Modelle
ollama list
```
