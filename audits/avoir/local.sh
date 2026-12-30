#!/usr/bin/env bash
# Carga de la auditoría en local, sin tocar producción. Necesita Postgres con PostGIS y PG* con permiso de crear bases.
# Uso: PGHOST=127.0.0.1 PGUSER=postgres PGPASSWORD=… audits/avoir/local.sh > resultado.txt
set -euo pipefail
cd "$(dirname "$0")"
../../supabase/tests/run.sh >&2
psql -qX -v ON_ERROR_STOP=1 -d avoir_test -f datos.sql >&2
(cd ../../services/gateway && npm ci --silent)
export PGURL="postgresql://$PGUSER:$PGPASSWORD@$PGHOST:5432/avoir_test"
node rest-local.mjs & A=$!
(cd ../../services/gateway && SUPABASE_URL=http://127.0.0.1:8090 SUPABASE_ANON_KEY=x TRUST_PROXY=1 PORT=8080 exec node --experimental-strip-types src/main.ts >/dev/null) & B=$!
trap 'kill $A $B; psql -qX -d postgres -c "drop database avoir_test with (force)"' EXIT
sleep 3
node carga.mjs 0.1 120; node carga.mjs 1 600
for x in 2 4 8 16 32 64 100; do node carga.mjs $x 60; done
