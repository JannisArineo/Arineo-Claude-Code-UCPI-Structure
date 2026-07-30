# Claude Code Token Tracker

VS Code Extension to track local token usage of Claude Code **and Codex CLI** sessions — per session, day, week, month, year, project, and engine.

## What it does

Claude Code (Enterprise) doesn't expose token usage directly. This extension hooks into Claude Code's `Stop`, `SubagentStop`, and `PostToolUse` events, logs all token data locally, and displays it in a VS Code sidebar panel.

Codex CLI has no hook system, but it already writes its own session logs (`~/.codex/sessions/**/rollout-*.jsonl`) including token-usage events. The extension reads those directly (no setup needed on the Codex side) and merges them into the same stats, tagged with `engine: "codex"`.

## Features

- Live token stats: Session / Today / Week / Month / Year
- **Claude vs. Codex split** — tokens and cost per engine, always visible under the session card
- **Per-project breakdown** — tokens and cost per working directory
- Cost estimation in EUR (separate configurable pricing per engine)
- Cache efficiency bar
- Tool breakdown (which tools Claude used how often)
- Top 5 longest turns per session/day
- Subagent frequency and cost share
- Clickable calendar with per-day detail view
- Preset pricing for Sonnet 4.6, Opus 4.8, Haiku 4.5 (Claude) and GPT-5 / GPT-5 mini (Codex)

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

Claude data is stored locally in `~/token-tracker/`:
- `token-log.json` — one entry per Claude response (includes `project` and `engine` fields)
- `tool-log.json` — one entry per tool call
- `prices.json` — model pricing config (written by the extension on first save)

Codex data is **not** copied anywhere — the extension reads Codex's own session logs under `~/.codex/sessions/` on every refresh (file-watched + polled every 30s) and merges them in-memory with `token-log.json`.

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
