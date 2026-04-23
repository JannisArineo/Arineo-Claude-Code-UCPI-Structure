### Project Repository Isolation Rule

Every individual project must have its own dedicated Git repository.

**The architecture repo contains only:**
- The workspace structure (`Privat/`, `Public-Arineo-Projects/`, `UCPI Regeln/`)
- Rules and policies (`CLAUDE.md`, `UCPI Regeln/`, `README.md`)
- Empty placeholders (`.gitkeep`)
- The example project template

**Each project inside `Privat/` or `Public-Arineo-Projects/` must:**
- Have its own separate Git repository
- Be initialized with `git init` inside the project folder
- Be pushed to the correct remote target (personal GitHub or Arineo GitHub organization) — never as a subfolder of the architecture repo

**This means:**
- `Privat/my-blog/` → own repo → pushed to personal GitHub
- `Public-Arineo-Projects/client-tool/` → own repo → pushed to Arineo GitHub organization

**Hard Rule:**
Never commit or push project code as part of the architecture repository.
Never initialize a project's git repo at the architecture repo root level.
Always initialize `git init` inside the project folder itself before doing anything else.
