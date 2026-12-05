# Revisiones sobre 01-arquitectura.md (database-reviewer, security-reviewer, tdd-guide)

## Hechos verificados contra la base real (ohmovnyeypeppswqxzhx, 2026-12-05)
- Migraciones aplicadas: vetcom_schema_inicial, enable_rls_default_deny, reset_repurpose_for_avoir, avoir_0001_init, avoir_0003_asset_live_view. (No existe 0002.)
- `position` tiene **18 filas**, `event` 0, `device` 6 (kinds app y hardware). → **No se puede `drop table position`**: hay que crear la nueva, copiar y renombrar.
- Extensiones: **timescaledb NO disponible** (PG17). Disponibles sin instalar: `pg_partman`, `pg_cron`, `pgtap`.
- Confirmado en 0001: `app_user_mod` y `<tabla>_tenant` son `for all` sin restricción de rol/columna.

## Hallazgos bloqueantes (corregir primero)
- [CRÍTICO] **Escalada a super_admin**: `app_user_mod` permite a cualquier usuario de la empresa `update app_user set role='super_admin' where id=auth.uid()`; `is_super_admin()` lee ese campo → ve todos los tenants. Fix: escritura de app_user solo admin/super_admin; trigger que impide cambiar `role`/`company_id` salvo super_admin. Test pgTAP de escalada.
- [CRÍTICO] **Reclamo de IMEIs / dispositivos**: `device_tenant` deja a cualquier usuario crear/editar `device`. Fix: device hardware solo por super_admin (o función); `identifier`,`kind`,`company_id` inmutables por trigger.
- [ALTO] **Escritura directa en tablas de ingesta**: `position`/`event`/`alarm` `for all` → cualquier usuario inserta posiciones/pánicos falsos por PostgREST. Fix: solo `select` (alarm: `update` de estado a operadores); revocar insert/update/delete a `authenticated` en position/event.
- [CRÍTICO] **Grants por defecto de Supabase a funciones nuevas** (anon/authenticated): `private.ingest` security definer debe vivir en schema no expuesto + `revoke execute` explícito + test `has_function_privilege`.
- [MEDIO] Helpers RLS: envolver en `(select ...)`; considerar `app_user.active`/`company.active`. `asset_live`: revocar `anon`; índice `(asset_id, ts desc)` o leer `device.last_position`. Sacar gist de `position.geom` (amplifica escrituras, nadie lo usa). Índices faltantes: `event.device_id`, `alarm.asset_id`, `alarm.operator_id`.

## Esquema propuesto (database-reviewer)
- Schemas `private` (funciones internas) y `collector_api` (lo único que ve el rol `collector`); revocados a public/anon/authenticated.
- `device`: `unique(identifier) where kind='hardware'`; `user_id` (solo kind=app); `status jsonb`, `status_at`, `last_position`, `last_position_ts`; check de identifier no vacío; fillfactor 70.
- `position` nueva **particionada diaria por `ts`** (pg_partman, premake 14 + alerta si <7), **PK `(device_id, ts)` = dedup**, `created_at`=received_at, índice `(asset_id, ts desc)`, sin FK ni gist. Migrar las 18 filas existentes.
- `event`: `unique(device_id, type, ts)`; sin particionar en piloto; lecturas de sensores de alto volumen van a `position.attributes`.
- `alarm`: `device_id`, `event_id` (sin FK), `last_event_ts`, `hits`; **índice único parcial `(coalesce(asset_id,device_id), type) where status<>'closed'`** = una alarma abierta por activo+tipo (reemplaza la ventana de 2 min y resuelve carreras); pánico repetido incrementa `hits`.
- 0005 protocolos: `protocol(name, status borrador|prueba|homologado|retirado, transport tcp|udp|app, port unique 5000-5049, active_version_id, retired_at)`; `protocol_version(definition jsonb, spec_path, approved_by/at, unique(protocol_id,version))` **inmutable tras aprobación (trigger)**; `test_case(frame bytea, expected jsonb, approved_by)`; `raw_frame` particionada diaria por `received_at`, `frame bytea <= 4096`, `remote_ip`, `decoded`, `error`, retención 30 d. Vista `quarantine` security_invoker. RLS: solo super_admin; escritura solo vía API admin/funciones.
- Rol `collector`: `login nobypassrls`, `statement_timeout 5s`, `search_path ''`; solo EXECUTE en `collector_api.ingest_device(text,jsonb)`, `collector_api.log_frames(jsonb)`, `collector_api.list_protocols()`. Conexión directa vía pooler (6543) + allowlist IP del VPS en Network Restrictions. Contraseña en EasyPanel.

## Funciones (database-reviewer)
- `private.ingest(device uuid, msgs jsonb) returns jsonb` security definer, `search_path=''`, nombres calificados (`public.st_point`): valida array ≤500; device activo o `{unknown:true}`; `jsonb_to_recordset`; ventana ts `now()-7d .. now()+5min`; lat/lon en rango; `insert ... on conflict do nothing` en position y event; **un update de device por lote** (last_report_at, last_position solo si más nueva, status mergeado); devuelve `{pos, evt, received}`. `company_id`/`asset_id` derivados SOLO de device.
- `collector_api.ingest_device(identifier, msgs)`: IMEI → device hardware activo → `private.ingest`; desconocido → `{unknown:true}` sin lanzar (el colector debe poder ACKear login).
- `public.ingest_app(install text, msgs)`: device por `user_id = auth.uid()` + `kind='app'` + identifier=install + usuario y empresa activos; si no → 42501. Solo `authenticated`.
- Pendiente de definir: alta del device `app` → propuesta `register_app_device(install)` o alta por admin.
- Trigger `after insert on event when type='panic'`: `insert into alarm ... on conflict (índice parcial) do update set hits=hits+1, last_event_ts=...`; ignora pánicos con ts > 10 min de antigüedad (buffers reenviados). Reintentos no disparan (evento duplicado no se inserta).
- Lote venenoso: un ts malformado aborta todo el lote (22007) → colector valida antes; la app debe partir el lote y descartar el elemento malo.

## Realtime (database-reviewer)
- Publicar **`alarm`** (bajo volumen). **No publicar `position`** (RLS por cambio×suscriptor; estimación: miles de evaluaciones/s con 50 operadores — estimado, no medido).
- Posiciones en vivo piloto: `postgres_changes` sobre `device` (1 update por lote) filtrado por company_id, o polling 5-10 s de `asset_live`. Escala: Broadcast privado por empresa desde trigger.
- `raw_frame` en homologación: Broadcast o polling corto, solo super_admin.
- Tabla particionada publicada → `publish_via_partition_root=true`. Web recarga alarmas abiertas al reconectar.

## Seguridad de ingesta (security-reviewer) — controles OBLIGATORIOS para piloto
1. Fix escalada `app_user_mod` y alta de device hardware solo super_admin (A1, E3).
2. Rol `collector` por conexión directa, search_path fijo, revoke public/anon (C1, C2).
3. company_id derivado solo de device + tests de aislamiento (C3).
4. TCP: maxConnections global/por puerto/por IP; `setTimeout` 30-60 s sin trama completa; buffer ≤ max_frame (cortar si excede sin delimitador); cerrar tras N errores; sin IMEI válido en 10 s → cerrar. UDP: ACK solo si decodifica **y** IMEI dado de alta, ACK ≤ tamaño de entrada; rate limit por IP e IMEI (A2, A3).
5. Intérprete: `repeat` ≤ max_repeat y ≤ bytes restantes, profundidad ≤2, chequeo de límites en todo acceso, tope de operaciones por trama, `Number.isFinite`, BigInt para u8, lat/lon en rango, descartar NaN; fuzz en CI (B1, B2).
6. `ingest()`: `type` por enum/lista blanca, `payload`/`attributes` con tope de tamaño y profundidad, ventana de ts (B3).
7. JSON Schema estricto (`additionalProperties:false`, topes); PDF tratado como dato no confiable (prompt injection); salida del modelo nunca a SQL/shell; dorados aprobados por humano (no por la IA); registro de quién aprobó (D1, D2).
8. API admin del colector: solo puerto interno o detrás de proxy TLS; validar firma/exp/aud del JWT; revalidar `app_user.role` en cada llamada; rate limit; auditoría de publicaciones (C4).
9. `ingest_app`: device solo desde auth.uid(); tope de lote (F1, F2).
10. Retención de `raw_frame` y tope de cuarentena por IP/IMEI/hora (G1, G2).
11. Revocar `anon` en `asset_live` (G3).
12. Aceptar y documentar el riesgo de suplantación de IMEI (TCP sin cifrar) (E1).
Otros: rate-limit por IP también en iptables/DOCKER-USER; confirmar en el spike que se ve la IP origen real (A4). PDF: solo super_admin, tope de tamaño/páginas, verificar tipo (D4). Tramas reales con IMEI no se mandan al LLM sin enmascarar; confirmar términos del proveedor LLM antes de subir specs bajo NDA (D3). Secretos en EasyPanel, logs redactados (C5).
**Diferibles**: APN privado/TLS; worker aislado para protocolos en prueba; alertas por salto imposible/cambio de IP; cola SQLite cifrada y pinning (obligatorios antes de producción según SECURITY.md); borrado por pedido automatizado; evaluación de proveedor LLM con NDA (obligatorio si las specs son confidenciales).
**Desconocido**: si EasyPanel conserva la IP origen / `network_mode: host` → spike.

## Estrategia de tests (tdd-guide)
- Herramientas: vitest + fast-check (gateway/shared), pgTAP con `supabase test db` sobre `supabase start` local (nunca producción), flutter_test + sqflite_common_ffi + fake_async; sin Playwright por ahora; sockets reales en 127.0.0.1 puerto 0.
- **Formato único de caso dorado** (fixture + homologación + `test_case`): `services/gateway/test/golden/<protocolo>/<caso>.json` = `{def, transport, input:{hex|ascii}, session, expect:{messages, ack, identifier, error}}`; runner `runGolden(file)`; floats con tolerancia 1e-6.
- Intérprete — primeros tests: (1) golden H02 posición + pánico por bit; (2) golden GT06 login → IMEI BCD + ACK exacto; (3) checksum inválido → `{error:'checksum'}` sin lanzar, sin mensajes ni ACK; (4) stream: trama partida en cada posición = entera; 2 pegadas = 2; basura previa resincroniza; (5) límites: len>max o `at` fuera de buffer → error controlado, buffer del framer ≤ max. Propiedades fast-check: decode nunca lanza y tiempo acotado; cualquier partición = misma salida; defs fuzz válidas por Schema no lanzan; spy sin lecturas fuera de [0,len). 200 runs en PR, 10k+ nocturno. `decode()` devuelve Result; el listener nunca cae.
- Listeners: `sim/` CLI+lib (`sendTcp(port, frames, {chunk, delay})`, `sendUdp`) que lee los dorados; casos: ACK de login, partidas/pegadas en TCP real, UDP con IMEI por datagrama, IMEI desconocido → ACK + raw_frame sin ingest, **ACK solo tras commit**, DB caída → sin ACK, desconexión a mitad de trama sin fuga, rate limit. DB fakeada acá.
- pgTAP (además de los listados): idempotencia (mismo lote 2× → igual filas, 2º devuelve pos=0); duplicados en mismo lote; orden (last_report_at/last_position no retroceden); aislamiento A/B en todas las tablas y `asset_live`; agent no cambia su role; tenant no crea/edita device hardware; no super_admin no ve protocol/raw_frame/quarantine; `has_function_privilege` (anon/authenticated sin private.ingest ni collector_api, anon sin ingest_app); ingest_app con install ajeno o usuario inactivo → 42501; rol collector no lee position; IMEI repetido en otra empresa → 23505; pánico→alarma (2 pánicos = 1 alarma hits=2; cerrar + nuevo = otra; ts >10 min no abre; concurrencia 2 sesiones = 1 alarma); rechazos lat=91 / ts fuera de ventana / >500; IMEI desconocido → unknown sin filas; particiones futuras ≥7 días.
- Flutter: cola offline (encola sin red, flush por lotes en orden, reintento 5xx sin duplicar, sobrevive reinicio); pánico (POST inmediato, backoff 2/4/8 con fake_async, sin red → cola + "no enviado", no queda detrás de posiciones); plugin de geolocalización detrás de interfaz fina y fakeado; 1 integración contra supabase local en job aparte.
- E2E pánico: script vitest con supabase local + gateway + sim; suscripción Realtime con JWT de tenant; N=50, p95; **gate de PR laxo (≤1000 ms local)**; la medición real (≤2 s tracker, ≤3 s app) va en job manual/nocturno contra un tenant de prueba en la nube. Verificar que Realtime con RLS no entrega a otro tenant.
- Homologación: `replay(defNueva, rawFrames, dorados)` → `{dorados:{pass,fail}, diffs}`; publicar → 409 si falla un dorado o falta aprobación; reforzado en DB (`publish_version` verifica test_case); versión publicada inmutable.
- CI: PR <5 min (lint+tsc, vitest unit+props, listeners, `supabase test db`, `flutter test`, `supabase db reset` de todas las migraciones); E2E local si cambian supabase/ o gateway; nocturno (fuzz 10k, E2E en nube, flutter integration). Cobertura 80% solo intérprete/framing/checksum, ~60% resto gateway, sin umbral para UI. Solo claves demo locales en CI.
- Orden sugerido: (1) migración + pgTAP en rojo; (2) runner dorados + H02; (3) framing/checksum + propiedades; (4) listeners + sim; (5) E2E; (6) replay/publicar; (7) Flutter.

## Decisiones pendientes para Martín
1. Retención de `position` (raw_frame 30 d está acordado como propuesta).
2. Alta del device `app` (auto-registro por usuario vs. alta por admin).
3. Plugin de geolocalización: `flutter_background_geolocation` (licencia paga en release Android) vs. `geolocator` + foreground service + sqflite.
4. Proveedor LLM para leer specs (modelo fuerte; términos de no-entrenamiento si hay NDA).
5. Primer equipo real a homologar en el piloto (modelo y su spec).
