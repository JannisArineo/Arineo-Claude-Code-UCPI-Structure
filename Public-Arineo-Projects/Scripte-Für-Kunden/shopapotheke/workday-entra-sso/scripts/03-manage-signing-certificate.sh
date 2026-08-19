#!/usr/bin/env bash
# Exportiert das aktuelle SAML-Signing-Zertifikat des Service Principals als Base64-Datei,
# die in Workday beim Trusted Identity Provider Setup hochgeladen wird.
#
# Entra ID generiert bei reiner Instanziierung der Galerie-App noch KEIN Zertifikat -
# das passiert erst, wenn die SAML-Konfiguration im Portal einmal gespeichert wird oder
# (wie hier) explizit per Graph-Action angefordert wird. Falls noch keins existiert, legt
# dieses Skript per addTokenSigningCertificate eins an (5 Jahre gueltig). Ein spaeteres
# Rollover ist ein separater, bewusster Schritt (nicht Teil dieses Skripts), weil er die
# bestehende Trust-Beziehung sofort bricht.
#
# Aufruf: ./03-manage-signing-certificate.sh ../params/generated/<date>-<customerName>.env
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source lib/common.sh

load_params "${1:?Parameterdatei fehlt}"
require_env TENANT_ID SUBSCRIPTION_ID APP_DISPLAY_NAME
ensure_az_session

sp_object_id=$(graph_get "servicePrincipals?\$filter=displayName eq '$APP_DISPLAY_NAME'" | jq -r '.value[0].id')
if [ -z "$sp_object_id" ] || [ "$sp_object_id" = "null" ]; then
  echo "Service Principal fuer '$APP_DISPLAY_NAME' nicht gefunden - erst 00-instantiate-app.sh laufen lassen." >&2
  exit 1
fi

sp=$(graph_get "servicePrincipals/$sp_object_id?\$select=keyCredentials")
cert_b64=$(echo "$sp" | jq -r '.keyCredentials[] | select(.usage == "Verify") | .key' | head -n1)

if [ -z "$cert_b64" ] || [ "$cert_b64" = "null" ]; then
  echo "Kein Signing-Zertifikat gefunden - lege eins an (5 Jahre gueltig)..."
  end_date=$(date -u -d "+5 years" +"%Y-%m-%dT00:00:00Z" 2>/dev/null || date -u -v+5y +"%Y-%m-%dT00:00:00Z")
  graph_post "servicePrincipals/$sp_object_id/addTokenSigningCertificate" "$(jq -n \
    --arg name "CN=$APP_DISPLAY_NAME SSO Certificate" \
    --arg end "$end_date" \
    '{displayName: $name, endDateTime: $end}')" >/dev/null

  sp=$(graph_get "servicePrincipals/$sp_object_id?\$select=keyCredentials")
  cert_b64=$(echo "$sp" | jq -r '.keyCredentials[] | select(.usage == "Verify") | .key' | head -n1)
fi

if [ -z "$cert_b64" ] || [ "$cert_b64" = "null" ]; then
  echo "Zertifikat konnte nicht angelegt/gefunden werden." >&2
  echo "Im Entra Admin Center pruefen: Enterprise Applications > $APP_DISPLAY_NAME > Single sign-on > SAML Certificates." >&2
  exit 1
fi

out_dir="../secrets"
mkdir -p "$out_dir"
out_file="$out_dir/$APP_DISPLAY_NAME-signing-cert.cer"
echo "$cert_b64" | base64 --decode > "$out_file" 2>/dev/null || echo "$cert_b64" > "$out_file"

echo "Zertifikat geschrieben nach: $out_file"
echo "Dieser Ordner ist gitignored - niemals manuell in Git aufnehmen."
echo "Naechster Schritt: Datei im Workday Trusted Identity Provider Setup hochladen"
echo "(siehe docs/workday-manual-checklist.md)."
