# OSRM propio (NC-04)

Motor de ruteo para Avoir (`route-optimize`, `eta-refresh`) y, más adelante, FlotaVisor. Sin `OSRM_URL` se usa el
servidor público, que funciona pero no tiene garantía de servicio ni permite volumen comercial.

1. El workflow `osrm` baja Argentina de Geofabrik, la procesa y publica el resultado en el release `osrm-argentina`.
2. EasyPanel → proyecto `auxiliares007` → **+ Servicio → Compose** → pegar `docker-compose.yml`. Usa ~20 MB de RAM (el mapa se lee del disco) y ~7 GB de disco.
3. Dominio con HTTPS al servicio `osrm`, puerto 5000. Probar:
   `curl 'https://<dominio>/route/v1/driving/-58.38,-34.60;-58.40,-34.61'` → `"code":"Ok"`.
4. Supabase → Edge Functions → Secrets: `OSRM_URL=https://<dominio>`.

El mapa se actualiza solo: el VPS mira una vez por día si hay uno nuevo. La corrida mensual del workflow (`schedule`)
solo funciona en la rama por defecto de GitHub; mientras sea `main`, relanzarlo con un push a `infra/osrm/`.
