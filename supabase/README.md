# Supabase (Avoir)

## Proyecto
- **Project ref:** `ohmovnyeypeppswqxzhx` (reutiliza el proyecto antes llamado "VETCOM";
  tablas previas vacías, eliminadas). Región `us-east-1`. Postgres 17 + PostGIS.
- Renombrar el proyecto a "Avoir" se hace desde el **dashboard** (no vía MCP/API).

## Migraciones
- `migrations/0001_init.sql` — **APLICADA**. Esquema núcleo multi-tenant (16 tablas) con
  PostGIS y **RLS activada** en todas, aislamiento por `company_id`
  (`current_company_id()` / `is_super_admin()`).

## Estado de advisors (revisado tras 0001)
Los datos están protegidos: RLS gatea todas las tablas (un rol `anon` ve 0 filas).
Avisos restantes, triados:
- **spatial_ref_sys sin RLS (ERROR):** tabla de referencia de PostGIS (SRIDs), datos
  públicos. La posee la extensión: no se puede habilitar RLS. Ojo: `anon` puede **escribirla**; se corrige moviendo PostGIS de esquema.
- **postgis en schema `public` (WARN):** hardening futuro = mover a schema `extensions`.
- **GraphQL expone tablas a anon/authenticated (WARN):** es discoverability del esquema vía
  pg_graphql, no acceso a datos (RLS protege las filas). No usamos GraphQL; se puede
  deshabilitar pg_graphql o revocar `select` a `anon` donde no aplique.
- **Funciones SECURITY DEFINER ejecutables (WARN):** `current_company_id`/`is_super_admin`
  son helpers de las políticas RLS (necesitan ser ejecutables por `authenticated`); para
  `anon` devuelven null/false, no filtran nada. Las de PostGIS (`st_estimatedextent`) son ruido.

## Pendiente
- Configurar Auth (proveedores, plantillas), buckets de Storage (fotos/firmas de formularios),
  canales de Realtime (posiciones/alarmas).
- Seed de un tenant demo + primer usuario admin para validar RLS punta a punta.
- Generar tipos TypeScript para el front.

## Pruebas
`supabase/tests/run.sh` corre las migraciones desde cero en una base descartable y después `tests/*.test.sql`
(RLS incluida). Lo corre el workflow `db` en cada PR.

## Avisos (NC-01)
`private.notify()` encola → `notify-dispatch` envía → historial en `notification`. Secretos de Edge Functions:

| Secreto | Para qué |
|---|---|
| `WA_PHONE_ID`, `WA_TOKEN` | Enviar por WhatsApp Cloud API |
| `WA_TEST_TEMPLATE=hello_world` | Solo con el número de prueba de Meta. Quitarlo al aprobar las plantillas |
| `WA_VERIFY_TOKEN`, `WA_APP_SECRET` | Webhook de estados: `/functions/v1/whatsapp-status`, campo `messages` |
| `RESEND_API_KEY`, `NOTIFY_FROM` | Email. Sin dominio verificado, Resend solo entrega al dueño de la cuenta |

Plantillas a aprobar en Meta (idioma `es_AR`, categoría utilidad), todas con el mismo cuerpo de 4 variables
(1 título, 2 detalle, 3 hora, 4 empresa): `alarma_iot`, `normalizacion_iot`, `panico`, `llegada`, `vencimiento`, `reporte_listo`, y para clientes finales `visita_en_camino`, `visita_llego`, `visita_encuesta`.
Ejemplo: `Aviso de Avoir: {{1}}. Detalle: {{2}}. Hora: {{3}}. Empresa: {{4}}. Revisalo en el panel.`

## Permisos (desde 0042)
Una función nueva nace **sin** permisos para nadie: cada migración tiene que darlos con `grant execute … to authenticated`.
`anon` solo ejecuta las `public_*`; si se agrega otra, sumarla a `tests/0042_permisos.test.sql`. Una tabla nueva con `company_id`
necesita además la política `sin_agentes` si no la deben leer los agentes de campo.
