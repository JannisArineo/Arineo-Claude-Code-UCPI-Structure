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
The folder location determines where a project may be published:

- Projects in `Public-Arineo-Projects` may only be pushed or published to the public Arineo GitHub organization:
  `https://github.com/orgs/arineo-gmbh`

- Projects in `Privat` may only be pushed or published to the user’s own private or personal GitHub repositories under their personal GitHub account.

### Separation Rule
- Never push a project from `Public-Arineo-Projects` to a personal GitHub repository unless explicitly instructed.
- Never push a project from `Privat` to the Arineo GitHub organization unless explicitly instructed.
- Never mix company/public-work projects with personal/private repository targets.

### Decision Rule
Before any repository, sync, remote, or publication-related action:
1. Identify the project’s top-level folder.
2. Map the project to the correct repository target.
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

The UCPI base repository (this repo) serves as the shared template that all UCPI employees pull to set up their workspace.

**What belongs in the base repo (push allowed):**
- `CLAUDE.md`
- `README.md`
- `PROJECT_SUMMARY.md`
- `UCPI Regeln/` (all rules and policies)
- `Privat/.gitkeep` (empty placeholder only)
- `Public-Arineo-Projects/example-project/` (template project only)

**What must NOT be pushed to the base repo:**
- Any actual client or work projects inside `Public-Arineo-Projects/`
- Any personal projects from `Privat/`
- Any project-specific files unrelated to structure, rules, or templates

**Rule:**
Before pushing this repository to the Arineo GitHub organization (`https://github.com/orgs/arineo-gmbh`), verify that `Public-Arineo-Projects/` contains only `example-project/` and nothing else.

If actual projects are present in `Public-Arineo-Projects/`, they must be pushed separately to their own repositories — never as part of the base repo.

This keeps the base repo clean, reusable, and free of client data for all UCPI employees.

