#!/usr/bin/env bash
# Corre todas las migraciones y las pruebas *.test.sql en una base descartable.
# Uso: supabase/tests/run.sh   (PGHOST/PGUSER/... apuntan a un Postgres con PostGIS y permiso de crear bases)
set -euo pipefail
cd "$(dirname "$0")/.."
DB=avoir_test
psql -qX -d postgres -c "drop database if exists $DB" -c "create database $DB" \
  -c "do \$\$ declare r text; begin foreach r in array array['anon','authenticated','service_role'] loop if exists (select 1 from pg_roles where rolname = r) then execute 'drop role ' || r; end if; end loop; end \$\$"
run() { psql -qX -v ON_ERROR_STOP=1 -d $DB -f "$1" >/dev/null; }
export PGOPTIONS='-c client_min_messages=warning'
run tests/setup.sql
for f in migrations/*.sql; do
  # 0009 (gateway TCP) no está aplicada en producción. pg_net y pg_cron los simula setup.sql.
  [[ $f == *0009_* ]] && continue
  sed -E 's/^create extension if not exists (pg_net|pg_cron);//' "$f" | psql -qX -v ON_ERROR_STOP=1 -d $DB >/dev/null || { echo "FALLA $f"; exit 1; }
done
for t in tests/*.test.sql; do run "$t" && echo "ok   $t" || { echo "FALLA $t"; exit 1; }; done
