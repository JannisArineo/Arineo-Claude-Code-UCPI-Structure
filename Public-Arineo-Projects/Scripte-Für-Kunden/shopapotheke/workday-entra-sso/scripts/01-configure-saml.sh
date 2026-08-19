#!/usr/bin/env bash
# Konfiguriert die SAML-Grundeinstellungen (Sign-on-Mode, Identifier, Reply URL) fuer die
# in 00-instantiate-app.sh angelegte Enterprise App.
#
# Braucht WORKDAY_ENTITY_ID und WORKDAY_REPLY_URL aus dem Workday-Tenant-Setup
# (Trusted Identity Provider Task, siehe docs/workday-manual-checklist.md).
#
# Aufruf: ./01-configure-saml.sh ../params/generated/<date>-<customerName>.env
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source lib/common.sh

load_params "${1:?Parameterdatei fehlt}"
require_env TENANT_ID SUBSCRIPTION_ID APP_DISPLAY_NAME WORKDAY_ENTITY_ID WORKDAY_REPLY_URL
ensure_az_session

sp=$(graph_get "servicePrincipals?\$filter=displayName eq '$APP_DISPLAY_NAME'" | jq -r '.value[0]')
sp_object_id=$(echo "$sp" | jq -r '.id')
app_id=$(echo "$sp" | jq -r '.appId')
if [ -z "$sp_object_id" ] || [ "$sp_object_id" = "null" ]; then
  echo "Service Principal fuer '$APP_DISPLAY_NAME' nicht gefunden - erst 00-instantiate-app.sh laufen lassen." >&2
  exit 1
fi

app_object_id=$(graph_get "applications?\$filter=appId eq '$app_id'" | jq -r '.value[0].id')

echo "Setze Identifier (Entity ID) und Reply URL auf der Application..."
graph_patch "applications/$app_object_id" "$(jq -n \
  --arg entity "$WORKDAY_ENTITY_ID" \
  --arg reply "$WORKDAY_REPLY_URL" \
  '{identifierUris: [$entity], web: {redirectUris: [$reply]}}')" >/dev/null

echo "Setze Sign-on-Mode auf SAML..."
graph_patch "servicePrincipals/$sp_object_id" '{"preferredSingleSignOnMode": "saml"}' >/dev/null

echo "Fertig. Naechster Schritt: 02-configure-claims-mapping.sh, dann 03-manage-signing-certificate.sh."
echo "Zum Gegenchecken im Entra Admin Center: Enterprise Applications > $APP_DISPLAY_NAME > Single sign-on."
