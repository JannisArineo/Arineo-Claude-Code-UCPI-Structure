# Claude Code Token Tracker

VS Code Extension to track local token usage of Claude Code sessions — per session, day, week, month, year, and project.

## What it does

Claude Code (Enterprise) doesn't expose token usage directly. This extension hooks into Claude Code's `Stop`, `SubagentStop`, and `PostToolUse` events, logs all token data locally, and displays it in a VS Code sidebar panel.

## Features

- Live token stats: Session / Today / Week / Month / Year
- **Per-project breakdown** — tokens and cost per working directory
- Cost estimation in EUR (configurable model pricing)
- Cache efficiency bar
- Tool breakdown (which tools Claude used how often)
- Top 5 longest turns per session/day
- Subagent frequency and cost share
- Clickable calendar with per-day detail view
- Preset pricing for Sonnet 4.6, Opus 4.7, Haiku 4.5

## Requirements

- Linux / WSL2
- Claude Code CLI
- VS Code with WSL extension
- Node.js (for building the VSIX)
- Python 3

## Setup (one command)

```bash
bash setup.sh
```

That's it. The script:
1. Copies hook scripts to `~/token-tracker/`
2. Registers `Stop`, `SubagentStop`, and `PostToolUse` hooks in `~/.claude/settings.json` (merges, does not overwrite existing settings)
3. Builds and installs the VS Code extension

After setup, reload VS Code: `Ctrl+Shift+P` → `Developer: Reload Window`

## Data storage

All data is stored locally in `~/token-tracker/`:
- `token-log.json` — one entry per Claude response (includes `project` field)
- `tool-log.json` — one entry per tool call
- `prices.json` — model pricing config (written by the extension on first save)

## Repository structure

```
token-tracker-extension/
├─ hooks/
│  ├─ hook.py          # Stop / SubagentStop hook
│  └─ tool-hook.py     # PostToolUse hook
├─ src/
│  └─ extension.js     # VS Code extension
├─ package.json
├─ setup.sh            # One-command setup
└─ README.md
```
