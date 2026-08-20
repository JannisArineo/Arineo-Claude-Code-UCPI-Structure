# Arineo Claude Code – Onboarding

Welcome to the Arineo Claude Code workspace.
This guide sets up your machine completely in ~5 minutes.

---

## Prerequisites

| Tool | Minimum version | Check |
|---|---|---|
| [Claude Code](https://claude.ai/code) | latest | `claude --version` |
| [VS Code](https://code.visualstudio.com) | 1.85+ | `code --version` |
| [Node.js](https://nodejs.org) | 18+ | `node --version` |
| [Git](https://git-scm.com) | 2.x | `git --version` |
| Python 3 | 3.9+ | `python3 --version` |

Enable the VS Code CLI (if `code` doesn't work in the terminal):
**Ctrl+Shift+P** → `Shell Command: Install 'code' command in PATH`

---

## Setup (one command)

Clone the repo and start setup:

```bash
git clone https://github.com/arineo-gmbh/UCPI-CLAUDE-CODE-Architecture.git
cd UCPI-CLAUDE-CODE-Architecture
bash scripts/setup-colleague.sh
```

Then reload VS Code: **Ctrl+Shift+P** → `Developer: Reload Window`

That's it.

---

## What gets installed

### VS Code Extensions

| Extension | Function |
|---|---|
| **Arineo Tools** | Sidebar with git workflows, new project, custom scripts |
| **Claude Token Tracker** | Shows Claude token usage per session |

### Git Hooks (active automatically after setup)

| Hook | When | What happens |
|---|---|---|
| `pre-push` | On every `git push` | Secrets scan, TypeScript check, commit message check |

Pushing directly to `main`/`master` is blocked — always use a feature branch + PR.
Skip the hook (emergency only): `git push --no-verify`

### Claude Code Workflows

| Workflow | Invocation | Function |
|---|---|---|
| `pre-pr-review` | In Claude Code: `/workflows` | Full AI review before every PR |

---

## Daily work

### Developing a new feature

```bash
git checkout -b feat/my-feature
# ... make changes ...
git add .
git commit -m "feat: short description of what and why"
git push  # ← pre-push hook runs automatically
```

### Before every pull request

Start the AI review in Claude Code:

1. **Ctrl+Shift+P** → `Claude: Open` (or open the Claude Code sidebar)
2. Type: `/workflows`
3. Select and start `pre-pr-review`

The review checks:
- Code quality, breaking changes, missing tests
- Security (secrets, SQL injection, XSS)
- Commit messages and documentation
- Automatically generates a draft PR description

### Creating a new project

In the **Arineo Tools sidebar** (left panel) → **Create new project**
Or directly: `bash scripts/new-projects-script/create-new-project.sh`

---

## Project Structure

```
UCPI-CLAUDE-CODE-Architecture/
├── Public-Arineo-Projects/          # Client projects & internal tools
│   ├── Tools-Für-Claude/            # VS Code extensions
│   │   ├── tool-arineo-vscode-dev-01/   # Arineo Tools extension
│   │   └── token-tracker-extension/     # Token tracker extension
│   └── Scripte-Für-Kunden/          # Client-specific scripts
├── scripts/
│   ├── setup-colleague.sh           # This setup script
│   ├── hooks/                       # Git hooks (versioned)
│   └── new-projects-script/         # Project generator
├── .claude/
│   ├── workflows/                   # Claude Code workflows
│   │   └── pre-pr-review.js         # PR review workflow
│   └── settings.json                # Claude Code configuration
├── UCPI Regeln/                     # Working rules (do not change)
├── LLM Brain/                       # Knowledge store for AI assistants
│   ├── UCPI WIKI/                   # Curated team knowledge base
│   └── Second Brain/                # Lessons learned
├── README.md                        # Full AI working rules (read by any LLM)
└── CLAUDE.md                        # Claude Code main config (pointer to README.md)
```

---

## Troubleshooting

**`code: command not found`**
→ Install the VS Code CLI: Ctrl+Shift+P → `Shell Command: Install 'code' command in PATH`

**Extension doesn't appear in VS Code**
→ Reload VS Code: Ctrl+Shift+P → `Developer: Reload Window`

**pre-push hook doesn't run**
→ Check: `ls -la .git/hooks/pre-push` — must be executable
→ Fix: `chmod +x .git/hooks/pre-push`

**Re-running setup**
→ `bash scripts/setup-colleague.sh` is idempotent — can be run any number of times

---

## Questions

Jannis Degen — jannis.degen@arineo.com
