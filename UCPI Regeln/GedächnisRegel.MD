## Persistent Project Memory

You must create and maintain a project memory file:

- `PROJECT_SUMMARY.md`

This file is required. Its purpose is to give future chats immediate operational context about the project without having to rediscover everything from scratch.

### Where it belongs
`PROJECT_SUMMARY.md` belongs in the root of each individual project — i.e. inside `Public-Arineo-Projects/<project>/` or `Privat/<project>/` — never in the root of this architecture repository. The architecture repo's own structure, rules, and conventions are already documented in `README.md` and `UCPI Regeln/ArchitekturRegel.MD`; a `PROJECT_SUMMARY.md` at the architecture repo root would only duplicate that content instead of giving project-specific context. Each project's summary describes that project's implementation, status, and decisions — not the shared workspace.

### Core Rule
- If `PROJECT_SUMMARY.md` does not exist, create it once you understand the repository well enough.
- If it already exists, keep it updated whenever meaningful project knowledge changes.
- Update it after important implementation work, architecture changes, structural changes, or decisions worth preserving.
- Treat this file as the durable memory of the project for future chats and coding sessions.

### Purpose
The file must help any future chat quickly understand:
- what the project does
- who or what it serves
- how it is structured
- which technologies and commands matter
- where the important files are
- what decisions and constraints already exist
- what changed recently
- what still needs attention

### Required Behavior
- Base the summary on the actual repository, code, and documentation.
- Do not guess or invent facts.
- If something is uncertain, mark it clearly.
- Keep the file concise, structured, and high-signal.
- Prefer updating existing sections over rewriting the entire file.
- Never include secrets, `.env*` values, tokens, credentials, or sensitive customer data.

### Recommended Structure
The file should usually contain:

1. **Project Overview**
   - what the project is
   - its main purpose
   - who it serves

2. **Current Status**
   - implementation status
   - active workstreams
   - known issues, risks, or unfinished areas

3. **Architecture Overview**
   - major components, services, apps, or modules
   - important data flows and boundaries
   - relevant integrations

4. **Tech Stack**
   - languages
   - frameworks
   - tooling
   - package manager
   - test and build setup

5. **Repository Structure**
   - important folders
   - entry points
   - core modules
   - where to start reading

6. **Development Workflow**
   - important commands for build, test, lint, typecheck, and local development
   - repository conventions worth knowing

7. **Key Decisions**
   - architectural decisions
   - implementation constraints
   - tradeoffs future work should respect

8. **Important Files**
   - the most relevant files for understanding the project
   - the best starting points for common tasks

9. **Recent Changes / Notes for Future Chats**
   - meaningful recent changes
   - why they were made
   - possible follow-up work

### Writing Style
- Write for a future engineer or coding agent with no prior context.
- Be explicit, concrete, and implementation-focused.
- Prefer short sections and bullet points over long prose.
- Preserve important context, not noise.
- Optimize for fast onboarding and practical usefulness.

### Freshness Check (automated, warning only)
A git pre-commit hook (`scripts/hooks/pre-commit`, installed via `scripts/setup-colleague.sh`) warns — without blocking the commit — when a project under `Public-Arineo-Projects/` is committed and its `PROJECT_SUMMARY.md` has not been touched in the last several commits to that project folder (default threshold: 5 commits, adjustable via `STALE_SUMMARY_THRESHOLD`). This is a plain git hook, so it fires regardless of which AI tool or human made the commit. Treat the warning as a prompt to check whether `PROJECT_SUMMARY.md` needs an update, not as a hard requirement to update it every time.

### Operational Rule
Before finishing any meaningful task, always ask:
- Should `PROJECT_SUMMARY.md` be created?
- Should `PROJECT_SUMMARY.md` be updated?

If yes, do it as part of the task.

### Quality Standard
A good `PROJECT_SUMMARY.md` should allow a future chat to answer these questions quickly:
- What is this project?
- How is it built?
- Where should I start reading?
- What matters right now?
- What changed recently?
- What should not be broken?