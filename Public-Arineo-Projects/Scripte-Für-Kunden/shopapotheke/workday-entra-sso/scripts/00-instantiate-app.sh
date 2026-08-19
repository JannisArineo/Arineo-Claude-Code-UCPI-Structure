#!/usr/bin/env bash
# Legt die Enterprise Application "Workday" aus der Entra-ID-Galerie an (idempotent:
# ueberspringt, wenn eine App mit APP_DISPLAY_NAME schon existiert).
#
# Benoetigt: Application Administrator (oder hoehere Rolle) im Ziel-Tenant.
#
# Aufruf: ./00-instantiate-app.sh ../params/generated/<date>-<customerName>.env
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source lib/common.sh

load_params "${1:?Parameterdatei fehlt}"
require_env TENANT_ID SUBSCRIPTION_ID APP_DISPLAY_NAME
ensure_az_session

existing_sp=$(graph_get "servicePrincipals?\$filter=displayName eq '$APP_DISPLAY_NAME'" | jq -r '.value[0].id // empty')
if [ -n "$existing_sp" ]; then
  echo "Service Principal existiert bereits (id: $existing_sp) - ueberspringe Instanziierung."
  exit 0
fi

echo "Suche Galerie-Template 'Workday'..."
template_id=$(graph_get "applicationTemplates?\$filter=displayName eq 'Workday'" | jq -r '.value[0].id // empty')
if [ -z "$template_id" ]; then
  echo "Kein Galerie-Template mit Namen 'Workday' gefunden." >&2
  echo "Pruefe im Entra Admin Center unter 'Enterprise Applications > New Application', ob der Name aktuell anders lautet." >&2
  exit 1
fi
echo "Template gefunden: $template_id"

echo "Instanziiere Enterprise App '$APP_DISPLAY_NAME'..."
result=$(graph_post "applicationTemplates/$template_id/instantiate" "{\"displayName\": \"$APP_DISPLAY_NAME\"}")

app_id=$(echo "$result" | jq -r '.application.appId')
app_object_id=$(echo "$result" | jq -r '.application.id')
sp_object_id=$(echo "$result" | jq -r '.servicePrincipal.id')

echo "Fertig."
echo "  Application (Client) ID: $app_id"
echo "  Application Object ID:   $app_object_id"
echo "  Service Principal ID:    $sp_object_id"
echo ""
echo "Hinweis: Direkt nach der Instanziierung dauert es typischerweise ein bis zwei Minuten,"
echo "bis die App im Entra Admin Center und ueber Graph vollstaendig abfragbar ist."
