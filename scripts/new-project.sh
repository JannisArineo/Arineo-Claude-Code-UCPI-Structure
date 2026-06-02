#!/usr/bin/env bash
set -euo pipefail

# ─────────────────────────────────────────────
#  Arineo – New Project Setup Script
#  Naming convention: Azure Naming Tool
#  Pattern: [type]-[workload]-[env]-[instance]
# ─────────────────────────────────────────────

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ARINEO_ORG="arineo-gmbh"

BOLD="\033[1m"
GREEN="\033[0;32m"
YELLOW="\033[1;33m"
CYAN="\033[0;36m"
RED="\033[0;31m"
RESET="\033[0m"

header() { echo -e "\n${BOLD}${CYAN}$1${RESET}"; }
ok()     { echo -e "${GREEN}✔ $1${RESET}"; }
warn()   { echo -e "${YELLOW}⚠ $1${RESET}"; }
err()    { echo -e "${RED}✖ $1${RESET}"; exit 1; }
ask()    { echo -e "${BOLD}$1${RESET}"; }

# ── Azure Naming Tool – Resource Type Abbreviations ──────────────────────────
declare -A RESOURCE_TYPES=(
  [func]="Azure Function"
  [app]="App Service / Web App"
  [api]="API Management"
  [logic]="Logic App"
  [flow]="Power Automate Flow"
  [af]="Azure Function (short)"
  [st]="Storage Account"
  [sql]="SQL Database"
  [kv]="Key Vault"
  [vm]="Virtual Machine"
  [vnet]="Virtual Network"
  [cr]="Container Registry"
  [aks]="Kubernetes Service"
  [pip]="Public IP"
  [script]="Script / Automation"
  [lib]="Library / SDK"
  [tool]="Tooling / CLI"
  [bot]="Bot / AI Agent"
  [int]="Integration"
  [rpt]="Report"
  [other]="Other / Custom"
)

# ── Environments ──────────────────────────────────────────────────────────────
declare -A ENVIRONMENTS=(
  [dev]="Development"
  [test]="Test / QA"
  [stage]="Staging"
  [prod]="Production"
  [shared]="Shared / Cross-env"
)

# ─────────────────────────────────────────────
echo ""
echo -e "${BOLD}╔══════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}║   Arineo – New Project Setup Wizard      ║${RESET}"
echo -e "${BOLD}╚══════════════════════════════════════════╝${RESET}"

# ── 1. Public or Private ──────────────────────────────────────────────────────
header "1/6 │ Project Visibility"
ask "Ist dieses Projekt öffentlich (Arineo/Kunde/Arbeitszeit) oder privat (persönlich)?"
echo "  [1] Public  → Public-Arineo-Projects/ → github.com/${ARINEO_ORG}"
echo "  [2] Privat  → Privat/               → persönliches GitHub"
read -rp "Auswahl (1/2): " VISIBILITY_CHOICE

case "$VISIBILITY_CHOICE" in
  1) PROJECT_VISIBILITY="public";  BASE_DIR="${REPO_ROOT}/Public-Arineo-Projects"; GITHUB_TARGET="org:${ARINEO_ORG}" ;;
  2) PROJECT_VISIBILITY="private"; BASE_DIR="${REPO_ROOT}/Privat";                GITHUB_TARGET="personal" ;;
  *) err "Ungültige Auswahl." ;;
esac
ok "Ziel: ${BASE_DIR}"

# ── 2. Resource Type ──────────────────────────────────────────────────────────
header "2/6 │ Resource Type (Azure Naming Tool)"
echo "Verfügbare Typen:"
for key in $(echo "${!RESOURCE_TYPES[@]}" | tr ' ' '\n' | sort); do
  printf "  %-8s %s\n" "[$key]" "${RESOURCE_TYPES[$key]}"
done
echo ""
read -rp "Resource Type (z.B. func, flow, script): " RESOURCE_TYPE
RESOURCE_TYPE="${RESOURCE_TYPE,,}"
[[ -z "$RESOURCE_TYPE" ]] && err "Resource Type darf nicht leer sein."

# ── 3. Workload / Project Name ────────────────────────────────────────────────
header "3/6 │ Workload / Projektname"
ask "Kurzer Projektname (nur Buchstaben, Zahlen, Bindestriche – z.B. 'backup', 'user-sync', 'euaz'):"
read -rp "Name: " WORKLOAD
WORKLOAD="${WORKLOAD,,}"
[[ ! "$WORKLOAD" =~ ^[a-z0-9-]+$ ]] && err "Ungültiger Name. Nur a-z, 0-9 und - erlaubt."

# ── 4. Environment ────────────────────────────────────────────────────────────
header "4/6 │ Environment"
for key in $(echo "${!ENVIRONMENTS[@]}" | tr ' ' '\n' | sort); do
  printf "  %-8s %s\n" "[$key]" "${ENVIRONMENTS[$key]}"
done
echo ""
read -rp "Environment (dev/test/stage/prod/shared): " ENVIRONMENT
ENVIRONMENT="${ENVIRONMENT,,}"
[[ -z "$ENVIRONMENT" ]] && err "Environment darf nicht leer sein."

# ── 5. Instance Number ────────────────────────────────────────────────────────
header "5/6 │ Instanznummer"
read -rp "Instanznummer (z.B. 01, 02 – Enter für 01): " INSTANCE
INSTANCE="${INSTANCE:-01}"
[[ ! "$INSTANCE" =~ ^[0-9]+$ ]] && err "Instanz muss eine Zahl sein."
INSTANCE=$(printf "%02d" "$((10#$INSTANCE))")

# ── Name generieren ───────────────────────────────────────────────────────────
PROJECT_NAME="${RESOURCE_TYPE}-${WORKLOAD}-${ENVIRONMENT}-${INSTANCE}"

header "6/6 │ GitHub Beschreibung"
ask "Kurze Projektbeschreibung für GitHub (1 Satz):"
read -rp "Beschreibung: " GITHUB_DESCRIPTION
[[ -z "$GITHUB_DESCRIPTION" ]] && GITHUB_DESCRIPTION="Arineo project: ${PROJECT_NAME}"

# ── Zusammenfassung ───────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}─────────────────────────────────────────────${RESET}"
echo -e "${BOLD}Zusammenfassung:${RESET}"
echo "  Projektname   : ${PROJECT_NAME}"
echo "  Ordner        : ${BASE_DIR}/${PROJECT_NAME}/"
echo "  GitHub Ziel   : ${GITHUB_TARGET}"
echo "  Beschreibung  : ${GITHUB_DESCRIPTION}"
echo "  Visibility    : ${PROJECT_VISIBILITY}"
echo -e "${BOLD}─────────────────────────────────────────────${RESET}"
read -rp "Fortfahren? (j/n): " CONFIRM
[[ "${CONFIRM,,}" != "j" ]] && echo "Abgebrochen." && exit 0

# ── Ordner anlegen ────────────────────────────────────────────────────────────
PROJECT_DIR="${BASE_DIR}/${PROJECT_NAME}"
[[ -d "$PROJECT_DIR" ]] && err "Ordner existiert bereits: ${PROJECT_DIR}"
mkdir -p "${PROJECT_DIR}"
ok "Ordner erstellt: ${PROJECT_DIR}"

# ── README anlegen ────────────────────────────────────────────────────────────
cat > "${PROJECT_DIR}/README.md" <<EOF
# ${PROJECT_NAME}

${GITHUB_DESCRIPTION}

## Details

| Feld         | Wert                  |
|--------------|-----------------------|
| Typ          | ${RESOURCE_TYPE}      |
| Workload     | ${WORKLOAD}           |
| Environment  | ${ENVIRONMENT}        |
| Instanz      | ${INSTANCE}           |
| Owner        | Arineo GmbH           |
| Erstellt     | $(date +%Y-%m-%d)     |

## Struktur

\`\`\`
${PROJECT_NAME}/
└── README.md
\`\`\`
EOF
ok "README.md erstellt"

# ── .gitignore anlegen ────────────────────────────────────────────────────────
cat > "${PROJECT_DIR}/.gitignore" <<'EOF'
.env
.env.*
*.local
node_modules/
dist/
build/
*.log
.DS_Store
Thumbs.db
EOF
ok ".gitignore erstellt"

# ── Git initialisieren ────────────────────────────────────────────────────────
cd "${PROJECT_DIR}"
git init -b main
git add .
git commit -m "init: ${PROJECT_NAME} – ${GITHUB_DESCRIPTION}"
ok "Git Repository initialisiert (branch: main)"

# ── GitHub Repo anlegen ───────────────────────────────────────────────────────
if command -v gh &>/dev/null; then
  echo ""
  ask "GitHub Repository jetzt anlegen und pushen? (j/n)"
  read -rp "Auswahl: " CREATE_GITHUB

  if [[ "${CREATE_GITHUB,,}" == "j" ]]; then
    if [[ "$PROJECT_VISIBILITY" == "public" ]]; then
      gh repo create "${ARINEO_ORG}/${PROJECT_NAME}" \
        --public \
        --description "${GITHUB_DESCRIPTION}" \
        --push \
        --source . \
        --remote origin
    else
      gh repo create "${PROJECT_NAME}" \
        --private \
        --description "${GITHUB_DESCRIPTION}" \
        --push \
        --source . \
        --remote origin
    fi
    ok "GitHub Repository angelegt und gepusht"
  fi
else
  warn "gh CLI nicht gefunden – GitHub Repo manuell anlegen."
  echo ""
  echo "Manuelle Schritte:"
  if [[ "$PROJECT_VISIBILITY" == "public" ]]; then
    echo "  1. Repo anlegen unter: https://github.com/organizations/${ARINEO_ORG}/repositories/new"
    echo "     Name: ${PROJECT_NAME}"
    echo "     Beschreibung: ${GITHUB_DESCRIPTION}"
    echo "     Visibility: Public"
  else
    echo "  1. Repo anlegen unter: https://github.com/new"
    echo "     Name: ${PROJECT_NAME}"
    echo "     Beschreibung: ${GITHUB_DESCRIPTION}"
    echo "     Visibility: Private"
  fi
  echo ""
  echo "  2. Dann pushen:"
  echo "     cd \"${PROJECT_DIR}\""
  if [[ "$PROJECT_VISIBILITY" == "public" ]]; then
    echo "     git remote add origin https://github.com/${ARINEO_ORG}/${PROJECT_NAME}.git"
  else
    echo "     git remote add origin https://github.com/<DEIN-USERNAME>/${PROJECT_NAME}.git"
  fi
  echo "     git push -u origin main"
fi

# ── Fertig ────────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}${BOLD}╔══════════════════════════════════════════╗${RESET}"
echo -e "${GREEN}${BOLD}║   Projekt erfolgreich angelegt!          ║${RESET}"
echo -e "${GREEN}${BOLD}╚══════════════════════════════════════════╝${RESET}"
echo ""
echo "  Pfad: ${PROJECT_DIR}"
echo ""
