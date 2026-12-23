# OSRM propio (NC-04)

Motor de ruteo para Avoir (`route-optimize`) y FlotaVisor (`fv-route-plan`). Hoy ambos usan el OSRM público
(`router.project-osrm.org`), que funciona pero no tiene garantía de servicio ni permite volumen comercial.

1. EasyPanel → proyecto `auxiliares007` → **+ Servicio → Compose** → pegar `docker-compose.yml`.
2. Dominio para el servicio `osrm` puerto 5000 (p. ej. `osrm.<dominio>`), con HTTPS.
3. Esperar a que termine `osrm-prep` (primer arranque, 20–30 min).
4. Probar: `curl 'https://osrm.<dominio>/route/v1/driving/-58.38,-34.60;-58.40,-34.61'` → `"code":"Ok"`.
5. Supabase Avoir → Edge Functions → Secrets: `OSRM_URL=https://osrm.<dominio>`. FlotaVisor: el mismo secreto.

Requisitos del VPS: 8 GB de RAM para el procesamiento inicial (después usa ~1,5 GB), 3 GB de disco.
Actualizar el mapa: borrar el volumen `osrm-data` y reiniciar (una vez por mes alcanza).
