#!/usr/bin/env bash
set -euo pipefail
base=${1:?URL base}
host=${2:?Host}
request() { curl --noproxy '*' -fsS --connect-timeout 5 --max-time 20 -H "Host: $host" "$base$1"; }
request /api/openapi.json | python3 -c 'import json,sys; p=json.load(sys.stdin)["paths"]; assert all("post" in p.get(k,{}) for k in ("/recurso-solar/horario","/calcular","/calcular-arranjo")), "missing HSP API contracts"'
request /api/health >/dev/null
request /_stcore/health | grep -qx ok
request / | python3 -c 'import sys; assert "streamlit" in sys.stdin.read().lower(), "dashboard not returned"'
echo "HSP API and dashboard smoke passed"
