#!/bin/sh
# Uso: restaurar.sh <copia sin extensión> <clave.txt> <URL destino>. El destino es un proyecto NUEVO de Supabase.
set -eu -o pipefail
B=$1; K=$2; U=$3; T=$(mktemp); trap 'rm -f "$T"' EXIT
[ "$(psql "$U" -XAtc "select to_regclass('public.company') is null")" = t ] || { echo "El destino ya tiene datos de Avoir: no lo piso." >&2; exit 1; }
age -d -i "$K" -o "$T" "$B.dump.age"
psql "$U" -Xq -v ON_ERROR_STOP=1 -c 'create schema if not exists extensions' -c 'create extension if not exists pgcrypto schema extensions' \
  -c 'create extension if not exists postgis schema public'
# Usuarios primero (app_user depende de ellos), después el esquema completo, después las tareas programadas.
pg_restore -d "$U" --no-owner --data-only --exit-on-error -n auth -t users -t identities "$T"
pg_restore -l "$T" | grep -vE ' SCHEMA - (public|private) | COMMENT - SCHEMA public ' > "$T.l"
# Un proyecto nuevo le da permisos a anon sobre todo lo que se crea en public: se quita antes, los reales vienen en la copia.
psql "$U" -Xq -v ON_ERROR_STOP=1 -c 'create schema if not exists private' \
  -c 'alter default privileges in schema public revoke all on tables from anon, authenticated, service_role' \
  -c 'alter default privileges in schema public revoke all on sequences from anon, authenticated, service_role' \
  -c 'alter default privileges in schema public revoke all on functions from anon, authenticated, service_role'
pg_restore -d "$U" --no-owner --exit-on-error -n public -n private -L "$T.l" "$T"; rm -f "$T.l"
pg_restore -d "$U" --no-owner --data-only --exit-on-error -n storage -t buckets "$T"
psql "$U" -XAt -c "select format('%s empresas, %s usuarios, %s equipos, %s posiciones, %s alarmas',
  (select count(*) from company),(select count(*) from app_user),(select count(*) from device),(select count(*) from position),(select count(*) from alarm))"
echo "Falta activar las tareas programadas:"; echo "  age -d -i clave.txt $B.cron.sql.age | psql <URL>   (con pg_cron y pg_net habilitadas)"
psql "$U" -Xq -v ON_ERROR_STOP=1 -c "insert into private.reenvio (marca) values ('restauracion-' || to_char(now(), 'YYYYMMDDHH24MI'))"
echo "Los teléfonos con la app del 29/12/2026 o posterior van a reenviar solos las últimas 72 h."
