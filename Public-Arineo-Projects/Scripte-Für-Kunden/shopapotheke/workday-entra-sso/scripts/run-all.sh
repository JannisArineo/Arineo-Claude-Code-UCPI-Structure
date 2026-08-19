#!/usr/bin/env bash
# Fuehrt alle Schritte 00-04 in Reihenfolge aus. Jedes Einzelskript ist idempotent und
# ueberspringt sich selbst, wenn der jeweilige Zustand schon existiert - erneutes
# Ausfuehren macht also nichts doppelt.
#
# --skip-workday ueberspringt nur 01-configure-saml.sh, solange WORKDAY_ENTITY_ID und
# WORKDAY_REPLY_URL noch nicht vom Workday-Admin geliefert wurden. 02-04 haben mit
# Workday nichts zu tun und laufen immer mit - falls dort doch mal ein Pflichtwert fehlt,
# bricht das jeweilige Einzelskript mit einer klaren Fehlermeldung ab.
#
# Aufruf: ./run-all.sh ../params/generated/<date>-<customerName>.env [--skip-workday]
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

params_file="${1:?Parameterdatei fehlt, z.B. ../params/generated/2026-08-04-shopapotheke.env}"
skip_workday=false
if [ "${2:-}" = "--skip-workday" ]; then
  skip_workday=true
fi

echo "== [00] Enterprise App instanziieren =="
./00-instantiate-app.sh "$params_file"

if [ "$skip_workday" = true ]; then
  echo ""
  echo "== [01] SAML-Konfiguration - UEBERSPRUNGEN (--skip-workday) =="
else
  echo ""
  echo "== [01] SAML-Konfiguration =="
  ./01-configure-saml.sh "$params_file"
fi

echo ""
echo "== [02] Claims-Mapping =="
./02-configure-claims-mapping.sh "$params_file"

echo ""
echo "== [03] Signing-Zertifikat exportieren =="
./03-manage-signing-certificate.sh "$params_file"

echo ""
echo "== [04] Zugriff zuweisen =="
./04-assign-access.sh "$params_file"

echo ""
if [ "$skip_workday" = true ]; then
  echo "Fertig. Nur 01 wurde uebersprungen - sobald WORKDAY_ENTITY_ID und WORKDAY_REPLY_URL"
  echo "in der Parameterdatei gesetzt sind, einfach nochmal ohne --skip-workday laufen"
  echo "lassen: 00/02/03/04 werden dann automatisch uebersprungen, nur 01 laeuft tatsaechlich."
else
  echo "Fertig. Alle Schritte durchgelaufen."
fi
