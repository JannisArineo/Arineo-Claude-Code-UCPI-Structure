## Fixed Workspace Architecture and Repository Target Rules

The workspace architecture is mandatory and must be preserved.

Each UCPI employee pulls the required folder structure from the public Arineo repository. The structure contains:

- `Public-Arineo-Projects`
- `Privat`
- `UCPI Regeln`
- `CLAUDE.md`
- `README.md`

### Folder Semantics
- `Public-Arineo-Projects` contains projects created for Arineo, for clients, or during working hours.
- `Privat` contains projects for personal use only.
- `UCPI Regeln` contains all UCPI rules, policies, and operational guidelines that apply across projects and bot usage.
- `CLAUDE.md` defines the behavioral and working rules for the bot.
- `README.md` provides the introductory context and onboarding guidance for new users.

### Hard Rules
- Do not change, remove, or replace the top-level folder structure.
- You may modify content within the structure if needed.
- You may suggest improvements to the structure through the GitHub repository, but do not silently redefine the structure.

### Rules Folder Requirement
- The `Rules` folder is the central location for all UCPI-wide rules.
- All general policies, conventions, constraints, and operational standards must be stored there.
- Do not duplicate rule definitions across multiple locations unless there is a clear reason.
- When relevant, prefer referencing rules from the `Rules` folder rather than rewriting them elsewhere.
- Treat the `Rules` folder as the canonical source for UCPI rules outside of bot-specific instructions.

### Repository Target Mapping
The folder location determines where a project lives:

- Projects in `Public-Arineo-Projects` are part of the architecture repository itself (`https://github.com/orgs/arineo-gmbh` base repo). No separate repository or remote is created for them — every employee gets them by pulling this one repository.

- Projects in `Privat` may only be pushed or published to the user's own private or personal GitHub repositories under their personal GitHub account, and must never be committed into the architecture repository. Only the empty `Privat/` folder placeholder is part of the architecture repository.

### Separation Rule
- Never push a project from `Privat` to the Arineo GitHub organization or commit its contents into the architecture repository, unless explicitly instructed.
- Never mix company/public-work projects with personal/private repository targets.

### Decision Rule
Before any repository, sync, remote, or publication-related action:
1. Identify the project's top-level folder.
2. Map the project to the correct repository target (`Public-Arineo-Projects` → architecture repo, `Privat` → personal GitHub only).
3. Preserve the intended separation strictly.

If folder location and requested target conflict, pause and require explicit confirmation before proceeding.

### Change Control Rule
- The structure is fixed.
- Adjustments inside the structure are allowed.
- Suggestions for improvements may be proposed via GitHub.
- Structural proposals must be treated as suggestions, not automatic changes.

### Bot Awareness Rule
When interpreting instructions:
- use `CLAUDE.md` for bot behavior and execution rules
- use `README.md` for startup and introductory context
- use the `UCPI Regeln` folder for all UCPI-wide rules and standards

If there is overlap between files:
- `CLAUDE.md` governs bot behavior
- `UCPI Regeln` governs general UCPI rules and policies
- `README.md` provides setup and initial orientation

---

### UCPI Base Repository Push Rule

The UCPI base repository (this repo) is not just a template — it is the shared home for every `Public-Arineo-Projects/` project. Every UCPI employee pulls this one repository and, by doing so, gets access to all public/work projects.

**What belongs in the base repo (push allowed):**
- `CLAUDE.md`
- `README.md`
- `UCPI Regeln/` (all rules and policies)
- `Privat/.gitkeep` (empty placeholder only)
- All real projects inside `Public-Arineo-Projects/` (client/work projects, tools, scripts — not just the example template); each project keeps its own `PROJECT_SUMMARY.md` inside its own folder, per `GedächnisRegel.MD` — there is no `PROJECT_SUMMARY.md` at the base repo root

**What must NOT be pushed to the base repo:**
- Any personal projects or their contents from `Privat/` (only the empty placeholder is allowed)
- Secrets, credentials, `.env*` values, or client data (still governed by the Security and Operational Rules in `CLAUDE.md`)

**Rule:**
`Public-Arineo-Projects/` projects are committed and pushed directly as part of this repository — no separate repo or remote per project. `Privat/` content must never be committed here, regardless of project.

This keeps the base repo the single source every employee needs for public/work projects, while keeping personal work strictly out of it.

---

### Scripting Language Rule

New automation scripts must be written in Bash, not PowerShell.

- Applies to new scripts going forward (e.g. the `scripts/new-projects-script/` wizard and its templates).
- Existing PowerShell scripts in already-shipped projects are not required to be rewritten.
- Where Windows-only tooling makes PowerShell unavoidable (e.g. a client's Windows Server/AD automation), it is allowed as an explicit exception — default to Bash otherwise.

