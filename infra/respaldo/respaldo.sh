#!/bin/sh
# Copia cifrada de la base cada 6 h, fuera de Supabase. Env: DATABASE_URL (rol de solo lectura), AGE_RECIPIENT (clave pública).
# La clave privada NO vive en este servidor: quien entre acá no puede leer las copias.
set -eu -o pipefail
DIR=${DIR:-/respaldos}; WWW=${WWW:-/tmp/www}; mkdir -p "$WWW"

copiar() {
  f="$DIR/avoir-$(date -u +%Y%m%dT%H%M%SZ)"
  pg_dump "$DATABASE_URL" -Fc -n public -n private -n auth -n storage | age -r "$AGE_RECIPIENT" -o "$f.tmp" &&
  # Las tareas programadas viven fuera de esos esquemas.
  psql "$DATABASE_URL" -XAtc "select format('select cron.schedule(%L,%L,%L);', jobname, schedule, command) from cron.job" \
    | age -r "$AGE_RECIPIENT" -o "$f.cron.sql.age" &&
  mv "$f.tmp" "$f.dump.age"
}

[ "${1:-}" = una ] && { copiar; exit; }
httpd -p 8080 -h "$WWW"   # solo publica la fecha de la última copia, para el monitoreo
while true; do
  if copiar; then
    date -u +%s > "$WWW/ultimo.txt"
    find "$DIR" -name 'avoir-*' -mtime +30 -delete   # recién después de una copia buena
    echo "copia ok $(date -u)"; sleep 21600
  else
    echo "FALLÓ la copia $(date -u); reintento en 10 min" >&2; rm -f "$DIR"/*.tmp; sleep 600
  fi
done
