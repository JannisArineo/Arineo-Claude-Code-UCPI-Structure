#!/usr/bin/env bash
# Weist eine Entra-ID-Gruppe der Enterprise App zu, damit deren Mitglieder die App im
# Access Panel sehen und sich einloggen duerfen. Ueberspringt, wenn die Zuweisung schon
# existiert.
#
# Aufruf: ./04-assign-access.sh ../params/generated/<date>-<customerName>.env
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source lib/common.sh

load_params "${1:?Parameterdatei fehlt}"
require_env TENANT_ID SUBSCRIPTION_ID APP_DISPLAY_NAME ASSIGNED_GROUP_OBJECT_ID
ensure_az_session

sp=$(graph_get "servicePrincipals?\$filter=displayName eq '$APP_DISPLAY_NAME'" | jq -r '.value[0]')
sp_object_id=$(echo "$sp" | jq -r '.id')
if [ -z "$sp_object_id" ] || [ "$sp_object_id" = "null" ]; then
  echo "Service Principal fuer '$APP_DISPLAY_NAME' nicht gefunden - erst 00-instantiate-app.sh laufen lassen." >&2
  exit 1
fi

# Die Default-Zugriffsrolle bei Galerie-Apps heisst "msiam_access" und hat eine echte,
# pro App generierte GUID - NICHT die Nullen-GUID. Immer dynamisch auslesen statt raten.
app_role_id=$(graph_get "servicePrincipals/$sp_object_id?\$select=appRoles" | jq -r '.appRoles[0].id // empty')
if [ -z "$app_role_id" ]; then
  echo "Keine App-Rolle am Service Principal gefunden." >&2
  exit 1
fi

existing=$(graph_get "servicePrincipals/$sp_object_id/appRoleAssignedTo" | jq -r --arg gid "$ASSIGNED_GROUP_OBJECT_ID" \
  '.value[] | select(.principalId == $gid) | .id')
if [ -n "$existing" ]; then
  echo "Gruppe ist der App bereits zugewiesen - fertig."
  exit 0
fi

echo "Weise Gruppe $ASSIGNED_GROUP_OBJECT_ID der App zu (Rolle: $app_role_id)..."
graph_post "servicePrincipals/$sp_object_id/appRoleAssignedTo" "$(jq -n \
  --arg principal "$ASSIGNED_GROUP_OBJECT_ID" \
  --arg resource "$sp_object_id" \
  --arg role "$app_role_id" \
  '{principalId: $principal, principalType: "Group", appRoleId: $role, resourceId: $resource}')" >/dev/null

echo "Fertig. Hinweis: 'Assignment required?' muss am Service Principal auf 'Yes' stehen,"
echo "sonst greift die Zuweisung nicht als Zugriffsbeschraenkung (nur als Sichtbarkeit im Access Panel)."
