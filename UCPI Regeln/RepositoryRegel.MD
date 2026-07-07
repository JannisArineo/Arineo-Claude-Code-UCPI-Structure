### Project Repository Isolation Rule

**`Public-Arineo-Projects/` projects live inside the architecture repository.**
Every employee pulls this one repository and, by doing so, gets access to every public/work project. Do not `git init` a separate repository inside a `Public-Arineo-Projects/` project folder, and do not create a separate GitHub remote for it. Commit and push it as a normal part of the architecture repository.

**`Privat/` stays excluded from the shared repository:**
- The `Privat/` folder itself must remain present and visible (e.g. via `.gitkeep`) so colleagues can see it exists.
- The actual contents of individual projects inside `Privat/` must NOT be committed or pushed to the architecture repository.
- Each project inside `Privat/` keeps its own separate Git repository, initialized with `git init` inside the project folder, and is pushed only to the user's personal GitHub account.

**The architecture repo contains:**
- The workspace structure (`Privat/`, `Public-Arineo-Projects/`, `UCPI Regeln/`)
- Rules and policies (`CLAUDE.md`, `UCPI Regeln/`, `README.md`)
- All actual projects inside `Public-Arineo-Projects/`
- Only placeholders (e.g. `.gitkeep`) for `Privat/` — never private project content

**This means:**
- `Privat/my-blog/` → own repo → pushed to personal GitHub → NOT part of the architecture repo
- `Public-Arineo-Projects/client-tool/` → part of the architecture repo → no separate repo, no separate remote

**Hard Rule:**
Never commit or push `Privat/` project content as part of the architecture repository.
Never create a separate Git repository for a project inside `Public-Arineo-Projects/`.
