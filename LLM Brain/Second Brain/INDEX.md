# Second Brain – Index (headings only)

This file is the central entry point into `LLM Brain/Second Brain/`. This is where **lessons learned** live – insights from completed tasks that cannot obviously be derived from code or documentation (e.g. a surprising bug, a workaround, a wrong assumption that turned out to be costly).

**For AI assistants:**
- Always read this index file to know which lessons already exist.
- Only load the full text of an individual lesson file when the topic is actually relevant.
- At the end of a task, **proactively** propose a new lesson entry if something genuinely non-obvious was learned – but only write the file after the user has agreed. No automatic, unconfirmed writing after every session.
- Trivial things or things that are clearly obvious from the code do not belong here.

**File format:** one file per lesson, short slug name (e.g. `2026-08-20-workday-sso-token-scope.md`), with short frontmatter:

```markdown
---
date: YYYY-MM-DD
tags: [topic, project]
---

# One-line title

Short description: what happened, what was the root cause, what do we do differently now.
```

**Mandatory when creating a lesson:** the new file must be added here in the index in the same step (filename + one-line heading).

---

- [2026-08-20-wsl-installation.md](2026-08-20-wsl-installation.md) — WSL installieren (Windows Subsystem for Linux)
- [2026-08-20-vscode-git-claude-setup.md](2026-08-20-vscode-git-claude-setup.md) — VS Code, Git & Claude Code einrichten
