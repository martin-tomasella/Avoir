#!/usr/bin/env bash
# Simulacro: copia la base de prueba con la imagen real, la restaura en otra vacía con los permisos por defecto de Supabase
# y exige mismos datos y mismos permisos. Corre después de run.sh. Uso: respaldo.sh [comando para correr un script de infra/respaldo]
set -euo pipefail
cd "$(dirname "$0")/../.."
RUN=${1:-bash}; T=$(mktemp -d); chmod 777 "$T"; export T
q() { psql -Xq -v ON_ERROR_STOP=1 "$@"; }
URL="postgresql://${PGUSER:-$(whoami)}:${PGPASSWORD:-x}@localhost:5432"; [[ ${PGHOST:-} == /* ]] && URL="postgresql://"
u() { echo "$URL/$1${PGHOST:+?host=$PGHOST}"; }
for d in sim_origen sim_destino; do q -d postgres -c "set client_min_messages=error" -c "drop database if exists $d" -c "create database $d"; done
trap 'for d in sim_origen sim_destino; do psql -Xq -d postgres -c "drop database if exists $d"; done' EXIT
pg_dump -Fc avoir_test | pg_restore -d sim_origen
sed '/^\(begin\|rollback\);/d' supabase/tests/fixtures.sql > "$T/fx.sql"
q -d sim_origen -c "create table auth.identities (id uuid primary key default gen_random_uuid(), user_id uuid)" -f "$T/fx.sql" >/dev/null
q -d sim_origen -c "insert into auth.identities (user_id) select id from auth.users" -c "insert into position (company_id, device_id, asset_id, ts, geom)
  select company_id, id, asset_id, now() - g * interval '1 minute', st_makepoint(-58.4, -34.6)::geography from device, generate_series(1, 5000) g"
for s in auth storage extensions net cron vault; do q -d sim_destino -c "create schema $s"; done
q -d sim_destino -c "alter default privileges in schema public grant all on tables to anon, authenticated, service_role" \
  -c "alter default privileges in schema public grant execute on functions to anon, authenticated, service_role"
pg_dump -s -n auth -n storage sim_origen | grep -vE 'CREATE SCHEMA|POLICY|public\.' | psql -Xq -d sim_destino >/dev/null 2>&1

age-keygen -o "$T/clave.txt" 2>/dev/null
DIR=$T AGE_RECIPIENT=$(age-keygen -y "$T/clave.txt") DATABASE_URL=$(u sim_origen) $RUN infra/respaldo/respaldo.sh una
B=$(ls "$T"/*.dump.age); $RUN infra/respaldo/restaurar.sh "${B%.dump.age}" "$T/clave.txt" "$(u sim_destino)"

huella() { q -d "$1" -At <<'S'
select 'datos', md5(string_agg(x, '|' order by x)) from (select t::text x from company t union all select t::text from app_user t union all select t::text from device t union all select t::text from position t) z;
select 'tablas', md5(string_agg(c.relname || r || p, ',' order by c.relname, r, p)) from pg_class c, unnest('{anon,authenticated,service_role}'::text[]) r, unnest('{select,insert,update,delete}'::text[]) p
 where relnamespace = 'public'::regnamespace and relkind = 'r' and relname <> 'spatial_ref_sys' and has_table_privilege(r, c.oid, p);
select 'funciones', md5(string_agg(f.proname || pg_get_function_identity_arguments(f.oid) || r, ',' order by f.proname, pg_get_function_identity_arguments(f.oid), r)) from pg_proc f, unnest('{anon,authenticated,service_role}'::text[]) r
 where pronamespace in ('public'::regnamespace, 'private'::regnamespace) and not exists (select 1 from pg_depend d where d.objid = f.oid and deptype = 'e') and has_function_privilege(r, f.oid, 'execute');
select 'políticas', md5(string_agg(tablename || policyname || coalesce(qual, '') || coalesce(with_check, ''), ',' order by tablename, policyname)) from pg_policies where schemaname = 'public';
S
}
diff <(huella sim_origen) <(huella sim_destino) && echo "ok   simulacro de restauración"
$RUN infra/respaldo/restaurar.sh "${B%.dump.age}" "$T/clave.txt" "$(u sim_destino)" 2>/dev/null && { echo "pisó un destino con datos"; exit 1; } || true
