#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  Arineo – New Project Setup Wizard
#  Naming: [type]-[customer]-[workload]-[region]-[env]-[instance]
#          (region optional: [type]-[customer]-[workload]-[env]-[instance])
#  Azure Naming Tool / CAF konform
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
TEMPLATES_DIR="${SCRIPT_DIR}/templates"
ARINEO_ORG="arineo-gmbh"

BOLD="\033[1m"; GREEN="\033[0;32m"; YELLOW="\033[1;33m"
CYAN="\033[0;36m"; RED="\033[0;31m"; RESET="\033[0m"

header() { echo -e "\n${BOLD}${CYAN}── $1 ${RESET}"; }
ok()     { echo -e "${GREEN}  ✔ $1${RESET}"; }
warn()   { echo -e "${YELLOW}  ⚠ $1${RESET}"; }
err()    { echo -e "${RED}  ✖ $1${RESET}"; exit 1; }
ask()    { echo -e "${BOLD}  $1${RESET}"; }

# ── Ressourcentypen (CAF / Azure Naming Tool) ─────────────────────────────────
declare -A RESOURCE_TYPES=(
  [func]="Azure Function App"
  [app]="App Service / Web App"
  [apim]="API Management"
  [logic]="Logic App"
  [flow]="Power Automate Flow"
  [st]="Storage Account"
  [sql]="Azure SQL Database"
  [cosdb]="Cosmos DB"
  [kv]="Key Vault"
  [vm]="Virtual Machine"
  [vnet]="Virtual Network"
  [cr]="Container Registry"
  [aks]="Kubernetes Service (AKS)"
  [pip]="Public IP Address"
  [rg]="Resource Group"
  [plan]="App Service Plan"
  [appi]="Application Insights"
  [script]="Script / Automation"
  [lib]="Library / SDK"
  [tool]="Tooling / CLI / Extension"
  [bot]="Bot / AI Agent"
  [int]="Integration / Connector"
  [rpt]="Report / Dashboard"
  [other]="Other / Custom"
)

# ── Azure Name-Limits pro Ressourcentyp ──────────────────────────────────────
declare -A NAME_MAX_LEN=(
  [st]=24 [kv]=24 [cr]=50 [vm]=15
  [aks]=63 [sql]=63 [cosdb]=44
  [func]=60 [app]=60 [apim]=50
)
declare -A NAME_NO_HYPHEN=([st]=1 [cr]=1)

# ── Bekannte Kunden ───────────────────────────────────────────────────────────
declare -A CUSTOMERS=(
  [ari]="Arineo (intern)"
  [euaz]="EUAZ"
  [afw]="AFW"
)

# ── Environments ──────────────────────────────────────────────────────────────
declare -A ENVIRONMENTS=(
  [dev]="Development"
  [test]="Test / QA"
  [stage]="Staging"
  [prod]="Production"
  [shared]="Shared / Cross-env"
)

# ── Regionen (optional) ───────────────────────────────────────────────────────
declare -A REGIONS=(
  [weu]="West Europe"
  [neu]="North Europe"
  [eus]="East US"
  [wus]="West US"
  [sea]="Southeast Asia"
  [global]="Global / keine Region"
)

# ── Templates ─────────────────────────────────────────────────────────────────
declare -A TEMPLATES=(
  [blank]="Leer (nur README, .gitignore, CLAUDE.md)"
  [azure-function]="Azure Function (Node.js v4)"
  [powershell-script]="PowerShell Script"
  [vscode-extension]="VS Code Extension (TypeScript)"
  [node-api]="Node.js REST API (Express + TypeScript)"
)

# ─────────────────────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}${CYAN}╔══════════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}${CYAN}║   Arineo – New Project Setup Wizard          ║${RESET}"
echo -e "${BOLD}${CYAN}╚══════════════════════════════════════════════╝${RESET}"

# ── 1. Public / Private ───────────────────────────────────────────────────────
header "1/8 │ Sichtbarkeit"
ask "Öffentlich (Arineo/Kunde) oder privat (persönlich)?"
echo "    [1] Public  → Public-Arineo-Projects/ → github.com/${ARINEO_ORG}"
echo "    [2] Privat  → Privat/                 → persönliches GitHub"
read -rp "  Auswahl (1/2): " VISIBILITY_CHOICE
case "$VISIBILITY_CHOICE" in
  1) PROJECT_VISIBILITY="public";  BASE_DIR="${REPO_ROOT}/Public-Arineo-Projects"; GITHUB_TARGET="org:${ARINEO_ORG}" ;;
  2) PROJECT_VISIBILITY="private"; BASE_DIR="${REPO_ROOT}/Privat";                GITHUB_TARGET="personal" ;;
  *) err "Ungültige Auswahl." ;;
esac
ok "Ziel: ${BASE_DIR}"

# ── 2. Ressourcentyp ──────────────────────────────────────────────────────────
header "2/8 │ Ressourcentyp (CAF / Azure Naming Tool)"
echo "  Verfügbare Typen:"
for key in $(echo "${!RESOURCE_TYPES[@]}" | tr ' ' '\n' | sort); do
  printf "    %-8s %s\n" "${key}" "${RESOURCE_TYPES[$key]}"
done
echo ""
read -rp "  Typ: " RESOURCE_TYPE
RESOURCE_TYPE="${RESOURCE_TYPE,,}"
[[ -z "${RESOURCE_TYPES[$RESOURCE_TYPE]+x}" ]] && warn "Unbekannter Typ '${RESOURCE_TYPE}' – wird trotzdem verwendet."

# ── 3. Kunde ──────────────────────────────────────────────────────────────────
header "3/8 │ Kunde / Owner"
echo "  Bekannte Kürzel:"
for key in $(echo "${!CUSTOMERS[@]}" | tr ' ' '\n' | sort); do
  printf "    %-8s %s\n" "${key}" "${CUSTOMERS[$key]}"
done
echo "    [neu]    Eigenes Kürzel eingeben"
echo ""
read -rp "  Kürzel: " CUSTOMER
CUSTOMER="${CUSTOMER,,}"
[[ -z "$CUSTOMER" ]] && err "Kürzel darf nicht leer sein."
[[ ! "$CUSTOMER" =~ ^[a-z0-9]+$ ]] && err "Nur a-z und 0-9 erlaubt (keine Bindestriche)."

# ── 4. Workload ───────────────────────────────────────────────────────────────
header "4/8 │ Workload / Projektname"
ask "Kurzer Name des Workloads (z.B. backup, user-sync, invoice-import):"
read -rp "  Workload: " WORKLOAD
WORKLOAD="${WORKLOAD,,}"
[[ ! "$WORKLOAD" =~ ^[a-z0-9-]+$ ]] && err "Nur a-z, 0-9 und - erlaubt."

# ── 5. Region (optional) ──────────────────────────────────────────────────────
header "5/8 │ Azure-Region (optional, Enter = überspringen)"
echo "  Verfügbare Kürzel:"
for key in $(echo "${!REGIONS[@]}" | tr ' ' '\n' | sort); do
  printf "    %-8s %s\n" "${key}" "${REGIONS[$key]}"
done
echo ""
read -rp "  Region (Enter = keine): " REGION
REGION="${REGION,,}"
if [[ -n "$REGION" && ! "$REGION" =~ ^[a-z0-9]+$ ]]; then
  err "Region: nur a-z und 0-9 erlaubt."
fi

# ── 6. Environment ────────────────────────────────────────────────────────────
header "6/8 │ Environment"
for key in $(echo "${!ENVIRONMENTS[@]}" | tr ' ' '\n' | sort); do
  printf "    %-8s %s\n" "${key}" "${ENVIRONMENTS[$key]}"
done
echo ""
read -rp "  Environment: " ENVIRONMENT
ENVIRONMENT="${ENVIRONMENT,,}"
[[ -z "$ENVIRONMENT" ]] && err "Environment darf nicht leer sein."

# ── 7. Instanz ────────────────────────────────────────────────────────────────
header "7/8 │ Instanznummer"
read -rp "  Instanz (Enter = 01): " INSTANCE
INSTANCE="${INSTANCE:-01}"
[[ ! "$INSTANCE" =~ ^[0-9]+$ ]] && err "Instanz muss eine Zahl sein."
INSTANCE=$(printf "%02d" "$((10#$INSTANCE))")

# ── Name generieren ───────────────────────────────────────────────────────────
if [[ -n "$REGION" ]]; then
  PROJECT_NAME="${RESOURCE_TYPE}-${CUSTOMER}-${WORKLOAD}-${REGION}-${ENVIRONMENT}-${INSTANCE}"
else
  PROJECT_NAME="${RESOURCE_TYPE}-${CUSTOMER}-${WORKLOAD}-${ENVIRONMENT}-${INSTANCE}"
fi

# ── Azure Namens-Validierung ──────────────────────────────────────────────────
MAX_LEN="${NAME_MAX_LEN[$RESOURCE_TYPE]:-90}"
NAME_LEN=${#PROJECT_NAME}

echo ""
echo -e "  Generierter Name: ${BOLD}${PROJECT_NAME}${RESET} (${NAME_LEN} Zeichen)"

if [[ $NAME_LEN -gt $MAX_LEN ]]; then
  warn "Azure-Limit für '${RESOURCE_TYPE}': max. ${MAX_LEN} Zeichen — aktuell ${NAME_LEN}."
  warn "Erwäge kürzere Workload- oder Kundenkürzel."
fi

if [[ -n "${NAME_NO_HYPHEN[$RESOURCE_TYPE]+x}" ]]; then
  CLEAN_NAME="${PROJECT_NAME//-/}"
  CLEAN_LEN=${#CLEAN_NAME}
  warn "'${RESOURCE_TYPE}' erlaubt keine Bindestriche."
  echo "  Azure-konformer Alternativname: ${BOLD}${CLEAN_NAME}${RESET} (${CLEAN_LEN} Zeichen)"
  if [[ $CLEAN_LEN -gt $MAX_LEN ]]; then
    warn "Auch der bereinigte Name überschreitet ${MAX_LEN} Zeichen (${CLEAN_LEN})."
  fi
fi

# ── 8. Template ───────────────────────────────────────────────────────────────
header "8/8 │ Template"
echo "  Verfügbare Templates:"
for key in $(echo "${!TEMPLATES[@]}" | tr ' ' '\n' | sort); do
  printf "    %-20s %s\n" "${key}" "${TEMPLATES[$key]}"
done
echo ""
read -rp "  Template (Enter = blank): " TEMPLATE_CHOICE
TEMPLATE_CHOICE="${TEMPLATE_CHOICE:-blank}"
[[ ! -d "${TEMPLATES_DIR}/${TEMPLATE_CHOICE}" ]] && err "Unbekanntes Template: ${TEMPLATE_CHOICE}"
ok "Template: ${TEMPLATE_CHOICE}"

# ── GitHub Beschreibung ───────────────────────────────────────────────────────
echo ""
ask "Kurze Projektbeschreibung für GitHub (1 Satz):"
read -rp "  Beschreibung: " GITHUB_DESCRIPTION
[[ -z "$GITHUB_DESCRIPTION" ]] && GITHUB_DESCRIPTION="Arineo project: ${PROJECT_NAME}"

# ── Zusammenfassung ───────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}  ─────────────────────────────────────────────────${RESET}"
echo -e "  ${BOLD}Zusammenfassung${RESET}"
echo "    Name        : ${PROJECT_NAME}"
echo "    Ordner      : ${BASE_DIR}/${PROJECT_NAME}/"
echo "    Template    : ${TEMPLATE_CHOICE}"
echo "    GitHub      : ${GITHUB_TARGET} (${PROJECT_VISIBILITY})"
echo "    Beschreibung: ${GITHUB_DESCRIPTION}"
echo -e "${BOLD}  ─────────────────────────────────────────────────${RESET}"
read -rp "  Fortfahren? (j/n): " CONFIRM
[[ "${CONFIRM,,}" != "j" ]] && echo "  Abgebrochen." && exit 0

# ── Ordner anlegen & Template kopieren ───────────────────────────────────────
PROJECT_DIR="${BASE_DIR}/${PROJECT_NAME}"
[[ -d "$PROJECT_DIR" ]] && err "Ordner existiert bereits: ${PROJECT_DIR}"
mkdir -p "${PROJECT_DIR}"

apply_template() {
  sed \
    -e "s|{{PROJECT_NAME}}|${PROJECT_NAME}|g" \
    -e "s|{{RESOURCE_TYPE}}|${RESOURCE_TYPE}|g" \
    -e "s|{{CUSTOMER}}|${CUSTOMER}|g" \
    -e "s|{{WORKLOAD}}|${WORKLOAD}|g" \
    -e "s|{{REGION}}|${REGION:-–}|g" \
    -e "s|{{ENVIRONMENT}}|${ENVIRONMENT}|g" \
    -e "s|{{INSTANCE}}|${INSTANCE}|g" \
    -e "s|{{DESCRIPTION}}|${GITHUB_DESCRIPTION}|g" \
    -e "s|{{DATE}}|$(date +%Y-%m-%d)|g" \
    "$1" > "$2"
}

while IFS= read -r -d '' src_file; do
  rel="${src_file#${TEMPLATES_DIR}/${TEMPLATE_CHOICE}/}"
  dst_file="${PROJECT_DIR}/${rel%.tpl}"
  mkdir -p "$(dirname "$dst_file")"
  if [[ "$src_file" == *.tpl ]]; then
    apply_template "$src_file" "$dst_file"
  else
    cp "$src_file" "$dst_file"
  fi
done < <(find "${TEMPLATES_DIR}/${TEMPLATE_CHOICE}" -type f -print0)

ok "Projektstruktur aus Template '${TEMPLATE_CHOICE}' erstellt: ${PROJECT_DIR}"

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
  read -rp "  Auswahl: " CREATE_GITHUB

  if [[ "${CREATE_GITHUB,,}" == "j" ]]; then
    if [[ "$PROJECT_VISIBILITY" == "public" ]]; then
      gh repo create "${ARINEO_ORG}/${PROJECT_NAME}" \
        --public \
        --description "${GITHUB_DESCRIPTION}" \
        --push --source . --remote origin
    else
      gh repo create "${PROJECT_NAME}" \
        --private \
        --description "${GITHUB_DESCRIPTION}" \
        --push --source . --remote origin
    fi
    ok "GitHub Repository angelegt und gepusht"
  fi
else
  warn "gh CLI nicht gefunden – GitHub Repo manuell anlegen."
  echo ""
  echo "  Manuelle Schritte:"
  if [[ "$PROJECT_VISIBILITY" == "public" ]]; then
    echo "    1. github.com/organizations/${ARINEO_ORG}/repositories/new"
  else
    echo "    1. github.com/new"
  fi
  echo "    2. Name: ${PROJECT_NAME} | Beschreibung: ${GITHUB_DESCRIPTION}"
  echo "    3. cd \"${PROJECT_DIR}\""
  if [[ "$PROJECT_VISIBILITY" == "public" ]]; then
    echo "       git remote add origin https://github.com/${ARINEO_ORG}/${PROJECT_NAME}.git"
  else
    echo "       git remote add origin https://github.com/<USERNAME>/${PROJECT_NAME}.git"
  fi
  echo "       git push -u origin main"
fi

# ── Fertig ────────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}${BOLD}╔══════════════════════════════════════════════╗${RESET}"
echo -e "${GREEN}${BOLD}║   Projekt erfolgreich angelegt!              ║${RESET}"
echo -e "${GREEN}${BOLD}╚══════════════════════════════════════════════╝${RESET}"
echo ""
echo "  Pfad: ${PROJECT_DIR}"
echo ""
