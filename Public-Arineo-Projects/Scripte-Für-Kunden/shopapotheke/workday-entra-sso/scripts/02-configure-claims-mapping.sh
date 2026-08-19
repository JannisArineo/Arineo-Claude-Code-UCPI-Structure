#!/usr/bin/env bash
# Legt eine Claims-Mapping-Policy an (NameID = SAML_NAMEID_ATTRIBUTE) und haengt sie an
# den Service Principal. Nur noetig, wenn Workday ein anderes Matching-Attribut braucht
# als den Entra-ID-Standard (meist userPrincipalName).
#
# Aufruf: ./02-configure-claims-mapping.sh ../params/generated/<date>-<customerName>.env
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source lib/common.sh

load_params "${1:?Parameterdatei fehlt}"
require_env TENANT_ID SUBSCRIPTION_ID APP_DISPLAY_NAME SAML_NAMEID_ATTRIBUTE
ensure_az_session

sp_object_id=$(graph_get "servicePrincipals?\$filter=displayName eq '$APP_DISPLAY_NAME'" | jq -r '.value[0].id')
if [ -z "$sp_object_id" ] || [ "$sp_object_id" = "null" ]; then
  echo "Service Principal fuer '$APP_DISPLAY_NAME' nicht gefunden - erst 00-instantiate-app.sh laufen lassen." >&2
  exit 1
fi

policy_display_name="Workday NameID Mapping - $APP_DISPLAY_NAME"
existing_policy=$(graph_get "policies/claimsMappingPolicies?\$filter=displayName eq '$policy_display_name'" | jq -r '.value[0].id // empty')

if [ -n "$existing_policy" ]; then
  echo "Claims-Mapping-Policy existiert bereits (id: $existing_policy) - ueberspringe Erstellung."
  policy_id="$existing_policy"
else
  echo "Lege Claims-Mapping-Policy an (NameID-Attribut: $SAML_NAMEID_ATTRIBUTE)..."
  # Graph erwartet bei ID nur den reinen Attributnamen ohne "user."-Praefix - das Praefix
  # steckt schon in Source. "user.userprincipalname" -> "userprincipalname".
  attr_id="${SAML_NAMEID_ATTRIBUTE##*.}"
  policy_definition=$(jq -nr --arg attr "$attr_id" '
    {
      ClaimsMappingPolicy: {
        Version: 1,
        IncludeBasicClaimSet: "true",
        ClaimsSchema: [
          {
            Source: "user",
            ID: $attr,
            SamlClaimType: "http://schemas.xmlsoap.org/ws/2005/05/identity/claims/nameidentifier"
          }
        ]
      }
    } | tostring
  ')
  result=$(graph_post "policies/claimsMappingPolicies" "$(jq -n \
    --arg name "$policy_display_name" \
    --arg def "$policy_definition" \
    '{definition: [$def], displayName: $name}')")
  policy_id=$(echo "$result" | jq -r '.id')
  echo "Policy angelegt: $policy_id"
fi

already_assigned=$(graph_get "servicePrincipals/$sp_object_id/claimsMappingPolicies" | jq -r --arg id "$policy_id" '.value[] | select(.id == $id) | .id')
if [ -n "$already_assigned" ]; then
  echo "Policy ist bereits an den Service Principal gehaengt - fertig."
  exit 0
fi

echo "Haenge Policy an den Service Principal..."
graph_post "servicePrincipals/$sp_object_id/claimsMappingPolicies/\$ref" "$(jq -n --arg id "$policy_id" \
  '{"@odata.id": ("https://graph.microsoft.com/v1.0/policies/claimsMappingPolicies/" + $id)}')" >/dev/null

echo "Fertig. Hinweis: Damit die Policy wirkt, muss am Service Principal zusaetzlich"
echo "'acceptMappedClaims: true' bzw. ein zugehoeriges App-Manifest-Flag gesetzt sein -"
echo "im Entra Admin Center unter 'Single sign-on > Attributes & Claims' gegenchecken."
