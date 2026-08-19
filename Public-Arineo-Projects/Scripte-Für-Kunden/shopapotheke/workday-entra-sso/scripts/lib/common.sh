#!/usr/bin/env bash
# Gemeinsame Helper fuer alle Skripte in diesem Projekt. Wird per `source` eingebunden.
set -euo pipefail

require_env() {
  local missing=0
  for var_name in "$@"; do
    if [ -z "${!var_name:-}" ]; then
      echo "Fehlt in der Parameterdatei: $var_name" >&2
      missing=1
    fi
  done
  if [ "$missing" -eq 1 ]; then
    exit 1
  fi
}

load_params() {
  local params_file="${1:?Pfad zur Parameterdatei fehlt, z.B. params/generated/2026-08-03-shopapotheke.env}"
  if [ ! -f "$params_file" ]; then
    echo "Parameterdatei nicht gefunden: $params_file" >&2
    exit 1
  fi
  # shellcheck disable=SC1090
  source "$params_file"
}

ensure_az_session() {
  require_env TENANT_ID SUBSCRIPTION_ID
  local current_tenant
  current_tenant=$(az account show --query tenantId -o tsv 2>/dev/null || echo "")
  if [ "$current_tenant" != "$TENANT_ID" ]; then
    echo "Aktuelle az-Session steckt nicht im erwarteten Tenant ($TENANT_ID)."
    echo "Bitte einloggen: az login --use-device-code --tenant \"$TENANT_ID\""
    exit 1
  fi
  az account set --subscription "$SUBSCRIPTION_ID"
}

graph_get() {
  az rest --method GET --url "https://graph.microsoft.com/v1.0/$1"
}

graph_patch() {
  az rest --method PATCH --url "https://graph.microsoft.com/v1.0/$1" --body "$2" --headers "Content-Type=application/json"
}

graph_post() {
  az rest --method POST --url "https://graph.microsoft.com/v1.0/$1" --body "$2" --headers "Content-Type=application/json"
}
