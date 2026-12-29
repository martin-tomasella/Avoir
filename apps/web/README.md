# Avoir Web

Front web (React + TS + Vite + Supabase + MapLibre GL).

## Correr en local
```bash
cd apps/web
cp .env.example .env     # completar con la URL y la clave publishable del proyecto
npm install
npm run dev              # http://localhost:5173
```

## Build
```bash
npm run build            # genera dist/ (estático)
npm run preview          # sirve el build
```

## Demo
Usuario sembrado: **demo@avoir.app / avoir1234** (tenant "Inteltech Demo").
Al entrar: mapa en vivo con 6 activos alrededor de Buenos Aires, lista lateral,
tabla de activos y alarmero.

## Despliegue (EasyPanel)
`apps/web/Dockerfile` (multi-stage: build con `node:22-alpine`, sirve `dist/` con
`nginx:alpine` + `nginx.conf`: fallback SPA y cabeceras de seguridad/CSP).
Las variables `VITE_*` se inyectan en build, como **build args** (en EasyPanel:
Build → Build args; contexto de build `apps/web`):

| Build arg | Requerido | Ejemplo |
|---|---|---|
| `VITE_SUPABASE_URL` | sí | `https://<proyecto>.supabase.co` |
| `VITE_SUPABASE_ANON_KEY` | sí | `sb_publishable_...` (clave pública) |
| `VITE_MAP_STYLE` | no | por defecto OpenFreeMap `https://tiles.openfreemap.org/styles/liberty` (oscuro: positron recoloreado); otro origen se agrega a la CSP |
| `VITE_COLLECTOR_URL` | no | por defecto el colector de EasyPanel; Diagnóstico consulta `/healthz` (necesita CORS) y su origen reemplaza al de la CSP |

```bash
docker build -t avoir-web \
  --build-arg VITE_SUPABASE_URL=https://<proyecto>.supabase.co \
  --build-arg VITE_SUPABASE_ANON_KEY=sb_publishable_... \
  apps/web
docker run -p 8080:80 avoir-web
```

## Estado
- Implementado: Auth (login), Mapa en vivo (OpenFreeMap + Realtime), Alarmas, Recorridos (calidad de datos, reproducción, CSV), Diagnóstico (colector, dispositivos, log de ingesta), Activos (listado). Sistema visual en `DESIGN.md`. Tests: `npm test`.
- Próximamente (fase B): Tareas, Formularios, Geozonas, Puntos de control, Jornadas, Usuarios.
