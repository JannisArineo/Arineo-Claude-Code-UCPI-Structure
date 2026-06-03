# Claude Code Token Tracker

VS Code Extension to track local token usage of Claude Code sessions — without API key access.

## What it does

Claude Code (Enterprise) doesn't expose token usage directly. This extension hooks into Claude Code's `Stop`, `SubagentStop`, and `PostToolUse` events via PowerShell hooks, logs all token data locally, and displays it in a VS Code sidebar panel.

## Features

- Live token stats: Session / Today / Week / Month / Year
- Cost estimation in EUR (configurable model pricing)
- Cache efficiency bar (how much of the input came from prompt cache)
- Tool breakdown (which tools Claude used how often)
- Top 5 longest turns per session/day
- Subagent frequency and cost share
- Clickable calendar with per-day detail view
- Preset pricing for Sonnet 4.6, Opus 4.7, Haiku 4.5

## Requirements

- Windows (PowerShell 5.1)
- Claude Code CLI with VS Code extension
- Node.js (for building the VSIX)

## Setup

1. Create `C:\Users\<you>\token-tracker\` and place the hook scripts there (see `hook.ps1`, `tool-hook.ps1`, `prices.json`)
2. Add the hooks to `~/.claude/settings.json` (Stop, SubagentStop, PostToolUse)
3. Build and install the extension:

```powershell
npm install
npx vsce package
code --install-extension claude-token-tracker-0.1.0.vsix
```

4. Open the **Claude Token Tracker** panel in the VS Code Activity Bar

## Data storage

All data is stored locally in `C:\Users\<you>\token-tracker\`:
- `token-log.json` — one entry per Claude response
- `tool-log.json` — one entry per tool call
- `prices.json` — model pricing config
