# Avoir: colector multiprotocolo con homologación asistida por IA y app de campo (blueprint)

> Documento destino: `/home/claude/avoir/plans/avoir-colector-y-app.md`
> Fuentes: `plans/_work/01-arquitectura.md` (diseño) y `plans/_work/02-revisiones.md` (revisiones de DB, seguridad y tests). **Donde chocan, manda 02-revisiones.md.**

---

## Objetivo

Piloto en unos 60 días (fecha objetivo **2027-02-03**) con dos piezas obligatorias:

1. **Colector multiprotocolo** (`services/gateway`, Node/TS). El circuito completo es: spec de aire (PDF) → decodificador declarativo (DSL JSON) generado o corregido por IA → puerto dedicado 5000-5049 → homologación con el equipo real y casos dorados aprobados por un humano → publicación → alta por IMEI y asignación a un cliente → normalización → Supabase (`collector_api.ingest_device` → `private.ingest`).
2. **App Flutter** (`apps/mobile`). Entra como protocolo `app` por `public.ingest_app` (HTTPS + JWT) y manda posición en background, estado, jornada y un botón de pánico virtual. Impacta en la web en tiempo real: alarmas por Realtime sobre `alarm` y posiciones en vivo por Realtime sobre `device`.

## Supuestos declarados

- **S1.** El esquema `public` de prod (ohmovnyeypeppswqxzhx) es el que dejan `supabase/migrations/0001_init.sql` y `0003_asset_live_view.sql`. En prod también existen `vetcom_schema_inicial`, `enable_rls_default_deny` y `reset_repurpose_for_avoir`, que no están en el repo. Se comprueba en P01 antes de tocar prod con `supabase db diff --linked --schema public`, que debe salir vacío salvo ruido de grants. Si no sale vacío, se frena y se reporta.
- **S2.** Las migraciones nuevas siguen la numeración del repo: `0004_…` a `0007_…`. A prod se aplican con la herramienta MCP de Supabase `apply_migration`, usando el nombre `avoir_000N_<nombre>` (la misma convención que ya tiene prod). **No se usa `supabase db push`**, porque el historial local y el de prod tienen versiones distintas.
- **S3.** Martín quiere que los cambios de Supabase y GitHub los haga el agente sin que él tenga que ejecutar nada. Hay una excepción, que viene de la regla 1 de `CLAUDE.md`: los pasos que **mueven datos en prod** (P04) piden su confirmación explícita antes de aplicarse.
- **S4.** Hay cosas que solo puede hacer Martín, porque no hay herramienta o porque es una regla del proyecto: el firewall de Hostinger, crear o configurar el servicio en EasyPanel, cargar secretos en EasyPanel, comprar y configurar el equipo físico y todos los logins. Cada paso las marca como **[Martín]**.
- **S5.** `services/gateway` y `apps/mobile` hoy solo tienen un README; no hay código. No existe `supabase/config.toml` (P01 corre `supabase init`). No hay `package.json` en la raíz (P02 crea los workspaces).
- **S6.** El piloto cuenta como **preproducción**. El pinning de certificados y la cola SQLite cifrada que pide `docs/SECURITY.md` quedan diferidos para después del piloto. Esa aceptación se registra en el checklist de salida (P16).
- **S7.** `pg_partman`, `pg_cron` y `pgtap` existen en la imagen local de `supabase start`, igual que en prod. TimescaleDB **no** está disponible. Se verifica en P04 con `select name from pg_available_extensions`.
- **S8.** La app registra posición **solo mientras la jornada está abierta** (privacidad por diseño). El pánico funciona siempre que haya sesión iniciada.
- **S9.** El pánico de la app se dispara manteniendo el botón 1,5 s, para evitar toques accidentales.

## Invariantes (se verifican al cerrar CADA paso)

| # | Invariante | Cómo se verifica |
|---|---|---|
| I1 | Todas las migraciones se aplican desde cero y los tests de DB pasan | `supabase db reset && supabase test db` |
| I2 | Typecheck y tests de TS en verde (desde P02) | `npm run typecheck --workspaces --if-present && npm test --workspaces --if-present` |
| I3 | Toda tabla de `public` tiene RLS. `anon` no tiene privilegios de escritura en `public`. Ninguna función de `private` ni de `collector_api` es ejecutable por `public`, `anon` o `authenticated` | `supabase/tests/00_invariants.test.sql` (se crea en P01 y se amplía en P05 y P06) |
| I4 | Prod coincide con el repo y no aparecen alertas nuevas de seguridad | MCP `list_migrations` y `get_advisors(type='security')`, sin ERROR nuevos |
| I5 | No se pierden las 18 posiciones existentes | prod: `select count(*) from telemetry.position` ≥ 18 (antes de P04: `public.position`) |
| I6 | No hay secretos en el repo | `git ls-files \| grep -E '(^\|/)\.env$'` vacío; las únicas claves que existen son las demo locales |
| I7 | Todo lo que se aplicó a prod queda registrado en la descripción del PR | revisión del PR |

## Convenciones

- Rama `feat/pNN-<slug>` (por ejemplo `feat/p01-rls-hardening`), **un PR por paso** contra `main` y squash merge.
- Commits con Conventional Commits: `fix(db): …`, `feat(gateway): …`, `test(db): …`, `ci: …`.
- Test primero en todos los pasos: el primer commit del PR deja los tests en rojo y el siguiente los pone en verde.
- Los cambios en prod se hacen siempre en un paso explícito, al final del PR y después de que I1 esté en verde en local. Nunca se corren tests contra prod: en prod solo hay consultas de verificación de lectura.
- Modelo: **fuerte** para SQL de seguridad, el intérprete binario, el código de sockets y el prompt de IA. **Default** para CI, UI y lo que sigue un patrón ya establecido.
- Después de cambiar el esquema se regeneran los tipos con `supabase gen types typescript --local > apps/web/src/lib/database.types.ts`.

---

## Decisiones de Martín (con default si no responde)

| # | Decisión | Se necesita antes de | Default si no responde |
|---|---|---|---|
| **M1** | Retención de `position` | P04 | **180 días** con `pg_partman` (`retention='180 days'`, `retention_keep_table=false`). Se cambia en `partman.part_config` sin migración. `raw_frame`: 30 días (ya acordado). |
| **M2** | Alta del device `app` | P05 | **Autorregistro**: `register_app_device(install)` al primer login. Queda un solo device `app` activo por usuario (si reinstala, el anterior se desactiva). El admin asigna el activo desde la web. |
| **M3** | Plugin de geolocalización | P12 | **`geolocator` + `flutter_foreground_task` + `sqflite`** (sin costo de licencia), detrás de la interfaz `LocationSource`. Si después se elige Transistorsoft, solo se reemplaza la implementación. |
| **M4** | Proveedor de LLM para leer specs | P10 | Modelo fuerte vía LiteLLM con un **proveedor de API paga y términos de no entrenamiento**. Mientras no se confirme, `LLM_ENABLED=false`: el DSL lo escribe a mano un agente en el repo y lo carga por la API admin. El piloto **no se bloquea**. |
| **M5** | Primer equipo real a homologar | Semana 3 (hay que comprarlo y configurarlo) | **Tracker compatible GT06/Concox** (spec pública, binario con CRC y login con IMEI). Ejercita el camino más difícil del DSL. |

---

## Grafo de dependencias

```
P01 ─┬──────────────► P04 ─► P05 ─┬─► P06 ──────────────┐
     │                ▲           ├─► P11a (web live)    │
     └─► P02 ─────────┘           ├─► P12 ─► P13 ─► P14 ─┼──────────┐
           │                      │                      ▼          │
           └─► P07 ─► P08 ────────┼──────────────────► P09 ─► P10 ─► P11b ─┐
P03 (spike) ───────────────────────┼──────────────────────▲                 │
                                  └──(P05+P09)─► P15 ─────────────────────┤
                                                                          ▼
                                                     P16 (piloto) ◄── P14, P15, P10, P11
```

| Ola | Pasos en PARALELO |
|---|---|
| 0 | P01 ∥ P03 |
| 1 | P02 ∥ P03 |
| 2 | P04 ∥ P07 |
| 3 | P05 ∥ P08 |
| 4 | P06 ∥ P11a ∥ P12 |
| 5 | P09 ∥ P13 |
| 6 | P10 ∥ P14 ∥ P15 |
| 7 | P11b |
| 8 | P16 |

P11 es un solo paso con dos PRs: **P11a** (alarmas y posiciones en vivo, depende de P05) y **P11b** (homologación y cuarentena, depende de P10).

---

## P01: Fix crítico de RLS (escalada, dispositivos, ingesta, `asset_live`), aplicado a prod

- **Depende de:** nada · **Paralelo con:** P03 · **Tier:** fuerte
- **Context brief**
  - Archivos: `supabase/migrations/0001_init.sql` (políticas actuales), `0003_asset_live_view.sql`. Nuevos: `supabase/config.toml` (sale de `supabase init`), `supabase/migrations/0004_rls_hardening.sql`, `supabase/tests/00_invariants.test.sql`, `supabase/tests/0004_rls_hardening.test.sql`.
  - Huecos confirmados en 0001:
    - `app_user_mod` es `for all` sin control de rol. Un `agent` puede ejecutar `update app_user set role='super_admin' where id=auth.uid()`, y como `is_super_admin()` lee ese campo, pasa a ver todos los tenants.
    - `device_tenant`, `position_tenant`, `event_tenant` y `alarm_tenant` son `for all`. Cualquier usuario puede reclamar IMEIs e insertar posiciones o pánicos falsos por PostgREST.
    - `0003` tiene `grant select on asset_live to anon`.
  - Decisiones:
    - `app_user`: se reemplaza `app_user_mod` por `app_user_ins`, `app_user_upd` y `app_user_del`, permitidas solo a super_admin o a `admin` de la misma empresa (helper `current_user_role()` security definer, `search_path=''`). Trigger `app_user_guard` `before insert or update`: si `current_user='authenticated'` y no es super_admin, se rechaza poner `role='super_admin'`, cambiar `company_id` o cambiar el `role` propio. El guard solo actúa para `authenticated`, para que las migraciones y el SQL de admin sigan funcionando.
    - `device`: `device_sel` de lectura para el tenant. Insert y delete solo super_admin. `revoke update on device from authenticated; grant update (asset_id, active) on device to authenticated`, con una política `device_upd` para los admin y subadmin de la empresa. Trigger `device_guard`: `identifier`, `kind` y `company_id` son inmutables salvo para super_admin.
    - `position` y `event`: se borra `*_tenant`. Queda solo una política `*_sel` y `revoke insert, update, delete … from anon, authenticated`.
    - `alarm`: `alarm_sel` para el tenant. Update solo para los roles admin, subadmin y operator de la empresa, con grant de columnas `(status, operator_id, assigned_at, closed_at, description)`. Sin insert ni delete para `authenticated`; las alarmas las crea el trigger de P05.
    - `revoke select on asset_live from anon`.
    - Las políticas nuevas envuelven los helpers en `(select …)`. Las políticas de las demás tablas (`group`, `asset`, …) **no se tocan** (cambio quirúrgico); el riesgo residual queda en Riesgos.
  - Patrón pgTAP para simular un usuario: `set local role authenticated; set local request.jwt.claims = '{"sub":"<uuid>","role":"authenticated"}';`. Los datos de prueba (dos empresas, usuarios en `auth.users` y `app_user` con roles agent, operator y admin, y un super_admin) se crean dentro de cada archivo con `begin; … rollback;`.
- **Tareas (test primero)**
  1. `supabase init`. Escribir `00_invariants.test.sql`: RLS en todas las tablas de `public` y `has_table_privilege('anon', …, 'INSERT')` falso en todas.
  2. Escribir `0004_rls_hardening.test.sql` y comprobar que **falla** sobre 0001+0003:
     - un agent se escala a super_admin → 0 filas o excepción, y su role no cambia;
     - un admin crea un usuario super_admin → error;
     - un admin cambia el `company_id` de otro usuario → error;
     - un tenant hace `insert into device` → 42501;
     - un admin hace `update device set identifier=…` → error;
     - un admin hace `update device set asset_id=…` → ok;
     - `insert into position` o `event` como authenticated → 42501;
     - `insert into alarm` → 42501, mientras que un operator puede hacer `update alarm set status='closed'`;
     - `has_table_privilege('anon','asset_live','select')` es falso;
     - aislamiento A/B: la empresa A no ve filas de B en `device`, `position`, `event`, `alarm` ni `asset_live`.
  3. Escribir `0004_rls_hardening.sql` hasta que todo esté en verde.
  4. **Prod**, en este mismo paso:
     - a) `supabase link --project-ref ohmovnyeypeppswqxzhx` + `supabase db diff --linked --schema public` (S1).
     - b) Revisión forense de lectura: `select id, company_id, role from app_user where role='super_admin'`. Tiene que salir solo Martín; si aparece otro, se frena y se reporta.
     - c) MCP `apply_migration(name='avoir_0004_rls_hardening')`.
     - d) Verificación de lectura: `select tablename, policyname, cmd from pg_policies where tablename in ('app_user','device','position','event','alarm')`, `has_table_privilege` de anon y authenticated, y `get_advisors(security)`.
- **Verificación:** `supabase start && supabase db reset && supabase test db`; en prod, las consultas de 4d.
- **Criterios de salida:** pgTAP en verde; la escalada falla; en prod `pg_policies` ya no tiene `app_user_mod` ni `*_tenant` en las cinco tablas; `anon` sin select en `asset_live`; la web sigue leyendo el mapa y las alarmas (smoke manual de Martín con su login).
- **Rollback:** se corrige hacia adelante. Si algo de la web se rompe, se agrega una política faltante en una migración `0004b`. Recrear las políticas viejas reabre una vulnerabilidad crítica y **no** se hace.

## P02: Monorepo, CI base y `packages/shared` (contrato canónico + JSON Schema del DSL)

- **Depende de:** P01 · **Paralelo con:** P03 · **Tier:** default
- **Context brief**
  - Nuevos: `package.json` en la raíz (`"workspaces": ["apps/web","services/gateway","packages/shared"]`, Node 22), `packages/shared/{package.json,src/canonical.ts,src/index.ts,schemas/canonical.schema.json,schemas/dsl.schema.json,test/schemas.test.ts}`, esqueleto de `services/gateway` (`package.json` con vitest y fast-check, `tsconfig.json`) y `.github/workflows/ci.yml`.
  - Contrato canónico (reemplaza el `DecodedMessage` del README del gateway):
    - `{kind:"position", ts, lat, lon, speed?, heading?, altitude?, satellites?, attributes?}`
    - `{kind:"event", ts, type, lat?, lon?, payload?}`, con `type` dentro de la lista blanca `panic|shift_start|shift_end|sensor_temp|sensor_hum|power_cut|input`
    - `{kind:"status", ts, battery?, gps?, permissions?, charging?}`
    - Lote ≤ 500 elementos; `attributes` y `payload` ≤ 4 KB.
  - JSON Schema del DSL (draft 2020-12, `additionalProperties:false` en todos los niveles). Vocabulario cerrado:
    - lectura: `split`, `at`/`type` (`u1`, `u2be`, `u2le`, `u4be`, `u4le`, `s1`…`s4le`, `u8be` con BigInt, `bcd`, `str`, `hex`), `repeat`;
    - transformaciones: `mul`, `add`, `bit`, `mask`, `enum`, `nmea`, `datetime`, `neg_if`;
    - condiciones: `match`/`when` con `equals`/`prefix`/`eq`;
    - además `framing` (`delimiter`/`length`), `checksum`, `ack`, `session.set_identifier`, `identifier`.
    - Topes: `framing.max` obligatorio y ≤ 4096; `messages` ≤ 32; `fields` ≤ 64; `repeat.max` ≤ 256; anidamiento ≤ 2.
    - Sin expresiones, sin regex y sin eval.
  - Los ejemplos H02 y GT06 de `01-arquitectura.md` §3 son los fixtures válidos. En el ejemplo, `max_frame` pasa a ser `framing.max`.
  - CI: job `node` (`npm ci`, typecheck, `vitest run`) y job `db` (`supabase/setup-cli`, `supabase start -x studio,imgproxy,inbucket,edge-runtime`, `supabase db reset`, `supabase test db`). Meta: menos de 5 minutos. Solo se usan claves demo locales.
- **Tareas (test primero):** `schemas.test.ts` con ajv (dependencia justificada: validar en la frontera de confianza). Los ejemplos H02 y GT06 validan. Tienen que fallar: una propiedad extra, `framing.max` ausente o mayor que 4096, `repeat.max` de 1000, un `type` de evento fuera de la lista blanca y un lote de 501. Después, los schemas y tipos, y por último `ci.yml`.
- **Verificación:** `npm ci && npm run typecheck -ws --if-present && npm test -ws --if-present`; el PR muestra los dos jobs de CI en verde.
- **Criterios de salida:** CI corre en cada PR y queda como check requerido en `main` (branch protection vía `gh api`); `@avoir/shared` exporta los tipos y los dos schemas.
- **Rollback:** revertir el PR; prod no se toca.

## P03: Spike EasyPanel y red (rango de puertos, IP de origen, firewall, latencia)

- **Depende de:** nada · **Paralelo con:** P01, P02 · **Tier:** default
- **Context brief**
  - Hay que confirmar tres cosas: (a) si EasyPanel (servicio Compose) acepta `ports: "5000-5049:5000-5049/tcp"` y `/udp`; (b) si el proceso ve la **IP pública real** del cliente o la del bridge de Docker (172.x). Si ve la del bridge, se usa `network_mode: host`; (c) la latencia del VPS al pooler de Supabase (us-east-1).
  - Nuevos: `infra/gateway/docker-compose.yml` y `infra/gateway/echo.mjs` (unas 20 líneas: un eco TCP/UDP que responde `remoteAddress`). Los hallazgos van en `infra/README.md`.
- **Tareas**
  1. Escribir el eco y el compose.
  2. **[Martín]** Crear el servicio Compose en EasyPanel y abrir 5000-5049 tcp/udp en el firewall de Hostinger.
  3. Desde una red externa (datos del celular): `nc -v <vps> 5000`, `echo hi | nc -u <vps> 5049`. Hay que comprobar que la IP que devuelve el eco es la pública.
  4. Medir `psql "<pooler 6543>" -c 'select 1'` × 100 desde el VPS y guardar p50 y p95.
  5. Probar una regla `hashlimit` en `DOCKER-USER` (por ejemplo 20 conexiones nuevas por minuto por IP) y documentar el comando.
- **Verificación:** la salida de `nc` muestra la IP pública; los tiempos quedan anotados en `infra/README.md`.
- **Criterios de salida:** queda decidido `ports:` o `network_mode: host`; firewall abierto; latencia medida (alimenta el presupuesto de p95 de P15); regla de rate limit documentada.
- **Rollback:** borrar el servicio en EasyPanel y cerrar el rango en el firewall.

## P04: Migración núcleo (device, position particionada con copia de las 18 filas, event, alarm)

- **Depende de:** P01, P02 · **Paralelo con:** P07 · **Tier:** fuerte
- **Context brief**
  - Nuevos: `supabase/migrations/0005_core_telemetry.sql` y `supabase/tests/0005_core_telemetry.test.sql`. Cambia `apps/web/src/lib/database.types.ts`.
  - Hechos de prod: `position` tiene **18 filas** (no se puede hacer drop), `device` tiene 6 (de tipo app y hardware) y `event` 0. TimescaleDB no existe.
  - **Riesgo resuelto:** las particiones hijas en `public` heredarían los grants por defecto de Supabase **sin RLS**, y se podrían leer de cualquier tenant consultando la hija directamente. Por eso la tabla particionada vive en el schema **`telemetry`**, que no está expuesto en la API y no tiene default privileges. Solo el padre recibe `grant select … to authenticated` más RLS.
  - Decisiones:
    - `create schema partman; create extension pg_partman schema partman; create extension pg_cron`; `revoke all on schema partman, telemetry from public, anon`; `grant usage on schema telemetry to authenticated`.
    - `alter table public.position rename to position_legacy; alter table public.position_legacy set schema telemetry`, y revoke de todo sobre ella. Se conserva y **se borra recién después del piloto**.
    - `telemetry.position`: columnas `company_id, device_id, asset_id, ts, geom geography(Point,4326), speed, heading, altitude, satellites, attributes, created_at` (created_at es el momento de recepción). `partition by range (ts)`, **PK `(device_id, ts)`, que es lo que deduplica**. Índice `(asset_id, ts desc)`. Sin FK y sin gist.
    - `partman.create_parent('telemetry.position','ts','1 day', p_premake:=14, p_start_partition:=<día mínimo de legacy>)`; retención según **M1**.
    - Copia: `insert into telemetry.position select … from telemetry.position_legacy on conflict do nothing`. Se verifica con `count = 18`; si no coincide, `raise` y la transacción se aborta.
    - RLS en el padre con la política `position_sel` de P01.
    - `asset_live` se recrea leyendo la última posición desde **`device.last_position`/`last_position_ts`** (`distinct on (asset_id)` el más reciente), con `security_invoker` y **sin anon**. Así `authenticated` **no necesita `select` sobre `telemetry.position`** (se elimina el riesgo de grants en particiones hijas y el lateral sobre ~194 particiones). Fijar `partman.part_config.inherit_privileges=false`. En la misma migración, **backfill de `device.last_position`/`last_position_ts`** desde las 18 filas copiadas, para que el mapa no quede vacío antes de P05. *(Revisión ALTO)*
    - `pg_cron`: `partman.run_maintenance_proc()` cada hora.
    - `device`: `create unique index device_hw_identifier_uq on device(identifier) where kind='hardware'`; `user_id uuid references app_user(id) on delete set null` con `check (kind='app' or user_id is null)`; `unique (user_id, identifier) where kind='app'`; `status jsonb not null default '{}'`, `status_at`, `last_position geography(Point,4326)`, `last_position_ts`; `check (identifier <> '')`; `fillfactor=70`.
    - `event`: `unique (device_id, type, ts)` y un índice `event(device_id)`.
    - `alarm`: `device_id uuid`, `event_id bigint` (sin FK), `last_event_ts`, `hits int not null default 1`. **Índice único parcial `alarm_open_uq on alarm ((coalesce(asset_id, device_id)), type) where status <> 'closed'`**, que reemplaza la ventana de 2 minutos. Índices `alarm(asset_id)` y `alarm(operator_id)`.
- **Tareas (test primero)**
  1. pgTAP:
     - existe `telemetry.position` particionada y hay ≥ 7 particiones futuras;
     - `has_table_privilege('authenticated', <una partición hija>, 'select')` es falso;
     - un IMEI repetido en otra empresa da 23505;
     - una segunda alarma abierta del mismo activo y tipo da 23505; después de cerrarla, otra abierta es ok;
     - en local, el seed de 18 filas en la tabla vieja termina en 18 filas en la nueva;
     - aislamiento A/B sobre `telemetry.position` vía `asset_live`.
  2. Escribir la migración.
  3. Regenerar los tipos.
  4. **Prod:**
     - a) Lectura previa: duplicados de `identifier` entre devices hardware y alarmas abiertas duplicadas por activo y tipo. Si hay, se reporta y se frena.
     - b) **Pedir confirmación a Martín**, porque mueve datos.
     - c) `apply_migration('avoir_0005_core_telemetry')`.
     - d) `select count(*) from telemetry.position` = 18, `select partman.show_partitions('telemetry.position')` y `get_advisors`.
- **Verificación:** `supabase db reset && supabase test db`; en prod, las consultas de 4d; el mapa web carga desde `asset_live`.
- **Criterios de salida:** I5 cumplido; las particiones hijas no son accesibles para `authenticated`; los advisors sin ERROR nuevos.
- **Rollback:** en una sola transacción: `drop table telemetry.position cascade` (la copia), `alter table telemetry.position_legacy set schema public; rename to position`, recrear `asset_live` de 0003 sin anon y restaurar la política de P01. Los datos originales nunca se borraron.

## P05: Funciones de ingesta, trigger de pánico y publicación Realtime (alarm + device)

- **Depende de:** P04 · **Paralelo con:** P08 · **Tier:** fuerte
- **Context brief**
  - Nuevos: `supabase/migrations/0006_ingest.sql` y `supabase/tests/0006_ingest.test.sql`; se amplía `00_invariants.test.sql`. Se borra `services/ingest/` (lo reemplaza SQL) y se ajusta la línea correspondiente del `README.md`.
  - Schemas `private` (funciones internas) y `collector_api` (lo único que verá el rol `collector`): `revoke all … from public, anon, authenticated`. **Cada función nueva lleva `revoke execute … from public, anon, authenticated` explícito**, porque Postgres y Supabase dan EXECUTE por defecto.
  - `private.ingest(p_device uuid, p_msgs jsonb) returns jsonb`, security definer, `set search_path=''`, nombres calificados (`extensions.st_point` o donde esté PostGIS; se verifica):
    - el array tiene que ser ≤ 500 y el device debe estar activo (si no, `{unknown:true}`);
    - `jsonb_to_recordset`; `ts` dentro de `now()-7d .. now()+5min`; lat en [-90,90] y lon en [-180,180]. **Los elementos inválidos (ts fuera de ventana, coordenadas, `type`) se descartan uno por uno y se cuentan en `rejected`; solo se lanza error por problemas estructurales (>500 elementos, JSON mal formado)**. Si no, un registro viejo en el buffer de un tracker bloquearía su ACK para siempre. *(Revisión ALTO)*
    - `type` en la lista blanca; `payload`/`attributes` deben ser objetos ≤ 4 KB (`octet_length(x::text)`; el tope de tamaño acota la profundidad);
    - `insert … on conflict do nothing` en `telemetry.position` y `public.event`;
    - **un solo `update device` por lote**: `last_report_at`; `last_position`/`last_position_ts` solo si el dato es más nuevo; `status` mergeado y `status_at` con el `status` más nuevo;
    - devuelve `{pos, evt, received, rejected}`;
    - `company_id` y `asset_id` salen **solo de device**.
  - `collector_api.ingest_device(p_identifier text, p_msgs jsonb)`: busca un device hardware activo con empresa activa y llama a `private.ingest`. Si el IMEI es desconocido devuelve `{unknown:true}` **sin lanzar**, porque el colector tiene que poder mandar el ACK del login. P06 la redefine con un parámetro de protocolo.
  - `public.ingest_app(p_install text, p_msgs jsonb)`, security definer: el device sale de `auth.uid()` + `kind='app'` + `identifier=p_install` + device, usuario y empresa activos. Si no cumple, 42501. EXECUTE solo para `authenticated`.
  - `public.register_app_device(p_install text) returns uuid` (**M2 default**): el install tiene entre 8 y 64 caracteres; el usuario debe estar activo; desactiva los otros devices `app` del usuario y hace upsert de `(company_id del usuario, kind app, user_id, identifier, protocol 'app')` con `on conflict (company_id, identifier) do update … where device.kind='app' and device.user_id = auth.uid()`; **si no se actualiza ni inserta ninguna fila → 42501** (evita que un usuario use el IMEI de un tracker de su empresa como install y lo secuestre). Solo `authenticated`. *(Revisión ALTO)*
  - Trigger `private.on_panic` `after insert on public.event for each row when (new.type='panic')`:
    - si `new.ts < now()-10 min` no hace nada (es un buffer reenviado);
    - si no, `insert into alarm(company_id, asset_id, device_id, event_id, type, status, event_ts, last_event_ts) values (…,'panic','active',…) on conflict ((coalesce(asset_id,device_id)), type) where status <> 'closed' do update set hits = alarm.hits+1, last_event_ts = greatest(alarm.last_event_ts, excluded.last_event_ts)`;
    - un evento duplicado no se inserta, así que no dispara.
  - Realtime: `alter publication supabase_realtime add table public.alarm, public.device`. **`position` no se publica.**
- **Tareas (test primero):** pgTAP con
  - idempotencia: el mismo lote dos veces deja las mismas filas y la segunda vez devuelve `pos=0`;
  - duplicados dentro del mismo lote;
  - `last_report_at` y `last_position` no retroceden;
  - lat 91, ts fuera de ventana y `type` inválido → descartados con `rejected=n` mientras el resto del lote se inserta; 501 elementos → error;
  - `register_app_device` con un install igual al IMEI de un device hardware existente → 42501 y el device queda intacto;
  - IMEI desconocido → `{unknown:true}` y 0 filas;
  - pánico → 1 alarma; 2 pánicos → 1 alarma con `hits=2`; cerrar y recibir un pánico nuevo → otra alarma; pánico con ts de hace más de 10 minutos → no abre alarma;
  - `ingest_app` con install ajeno, usuario inactivo o empresa inactiva → 42501;
  - `register_app_device` dos veces → un solo device activo;
  - `has_function_privilege` (I3): anon y authenticated sin `private.ingest` ni `collector_api.*`, anon sin `ingest_app`;
  - `alarm` y `device` están en `pg_publication_tables` y `position` no.

  Después se escribe la migración, se regeneran los tipos y se aplica a **prod** (`apply_migration('avoir_0006_ingest')`) con verificación de lectura sobre `pg_proc`/`has_function_privilege` y `get_advisors`.
- **Verificación:** `supabase db reset && supabase test db`; MCP `get_advisors(security)`.
- **Criterios de salida:** todos los tests de la lista en verde; `services/ingest` eliminado; prod con las funciones y la publicación.
- **Rollback:** migración de reversa (`drop function …; drop trigger …; alter publication … drop table …`). No afecta datos.

## P06: Migración de protocolos y rol `collector`

- **Depende de:** P05 · **Paralelo con:** P11a, P12 · **Tier:** fuerte
- **Context brief**
  - Nuevos: `supabase/migrations/0007_protocols.sql` y `supabase/tests/0007_protocols.test.sql`.
  - Tablas:
    - `public.protocol(id, name unique, status check in ('borrador','prueba','homologado','retirado'), transport check in ('tcp','udp','app'), port int unique check (port between 5000 and 5049), active_version_id, retired_at)`. Los puertos **no se reutilizan nunca**: el `unique` alcanza (`ponytail:` techo de 50 protocolos en toda la vida del sistema; si se llega, se agrega un rango).
    - `public.protocol_version(id, protocol_id, version int, definition jsonb, spec_path, golden_report jsonb, created_by, approved_by, approved_at, unique(protocol_id, version))`, con un trigger que **rechaza update y delete si `approved_at` no es nulo**.
    - `public.test_case(id, protocol_id, name, frame bytea, session jsonb, expected jsonb, approved_by not null, approved_at)`.
    - `telemetry.raw_frame(id bigint identity, received_at, protocol_id, port, transport, remote_ip inet, identifier, device_id, version_id, frame bytea check (octet_length(frame) <= 4096), decoded jsonb, error text)`, particionada por día en `received_at` con partman, retención de 30 días y PK `(id, received_at)`.
  - RLS: en las cuatro tablas, solo super_admin (`for all using ((select is_super_admin()))`). `grant select` solo sobre el padre de `raw_frame`.
  - Vista `public.quarantine` (security_invoker): `raw_frame where device_id is null`, agrupada por `identifier, protocol_id`, con `count`, `max(received_at)` y `array_agg(distinct remote_ip)`. `revoke all … from anon`.
  - Vista **`public.raw_frame_v`** (security_invoker, `revoke all … from anon`, solo super_admin por RLS del padre): es lo que leen la web (polling de Homologación) y la API admin (replay), porque `telemetry` no está expuesto en la API. *(Revisión ALTO)*
  - Bucket privado **`specs`**: `insert into storage.buckets (id,name,public) values ('specs','specs',false)` + políticas en `storage.objects` solo para super_admin; `[storage.buckets.specs]` en `config.toml` para local. *(Revisión ALTO)*
  - Funciones:
    - `public.assign_port(protocol_id)`: super_admin; asigna el puerto libre más bajo y pone `status='prueba'`.
    - `public.publish_version(version_id)`: super_admin; exige `golden_report.fail = 0`, `golden_report.def_hash = md5(definition::text)`, `golden_report.cases = count(test_case aprobados del protocolo)` y al menos un caso; setea `approved_by/at`, `active_version_id` y `status='homologado'`. Si no se cumple, `raise` con errcode `P0001`, que la API traduce a 409.
    - `public.assign_device(identifier, company_id, asset_id, protocol_name)`: super_admin; crea el device hardware.
  - Rol: `create role collector nologin noinherit nobypassrls`; `alter role collector set statement_timeout='5s'`; `alter role collector set search_path=''`; `grant usage on schema collector_api`; EXECUTE solo sobre:
    - `collector_api.ingest_device(p_protocol_id uuid, p_identifier text, p_msgs jsonb)`: redefine la de P05, borra la versión de dos argumentos y **exige `protocol.status='homologado'`** y `device.protocol = protocol.name`;
    - `collector_api.log_frames(p_frames jsonb)`: ≤ 500 por lote; marca `device_id` si el IMEI está dado de alta;
    - `collector_api.list_protocols()`: protocolos en prueba u homologados con puerto, transport y definición (la activa si está homologado, la última versión si está en prueba).
  - **La contraseña no va en la migración.** En local, `supabase/seed.sql` hace `alter role collector login password 'collector-local'` (credencial demo). En prod, el agente hace `alter role collector login password …` vía MCP `execute_sql` con un valor generado que **[Martín]** carga en EasyPanel (no queda en el repo ni en los logs).
- **Tareas (test primero):** pgTAP con
  - un no super_admin no ve `protocol`, `protocol_version`, `test_case`, `quarantine` ni `raw_frame`;
  - `update` de una versión aprobada → error;
  - `publish_version` sin casos, con un fail o con hash distinto → P0001; con todo en verde → homologado;
  - `assign_port` dos veces en dos protocolos → 5000 y 5001; un puerto retirado no se reutiliza;
  - el rol collector no lee `telemetry.position` ni `public.*` (42501) y sí ejecuta las tres funciones;
  - `ingest_device` con protocolo en prueba → 0 filas en `position`;
  - `frame` de 4097 bytes → rechazado;
  - ≥ 7 particiones futuras en `raw_frame`.

  Después, la migración y **prod** (`apply_migration('avoir_0007_protocols')`, la contraseña del rol y **[Martín]** la allowlist de la IP del VPS en Network Restrictions de Supabase, lo que afecta solo a las conexiones Postgres directas o por pooler).
- **Verificación:** `supabase db reset && supabase test db`; en prod `select rolname, rolbypassrls from pg_roles where rolname='collector'` y `get_advisors`.
- **Criterios de salida:** el rol collector solo tiene esas tres funciones; la publicación está reforzada en la DB.
- **Rollback:** migración de reversa (`drop` de las tablas nuevas y del rol, y restaurar `ingest_device` de dos argumentos). Las tablas están vacías en prod.

## P07: Intérprete DSL, runner de casos dorados y propiedades

- **Depende de:** P02 · **Paralelo con:** P04, P05 · **Tier:** fuerte
- **Context brief**
  - Nuevos: `services/gateway/src/dsl/{read.ts,transform.ts,decode.ts}`, `services/gateway/test/golden/{h02,gt06}/*.json`, `test/golden.test.ts`, `test/props.test.ts` y `test/runGolden.ts`.
  - `decode(def, frame: Buffer, session) → {ok:true, messages, identifier?, sessionPatch?} | {ok:false, error}`. **Nunca lanza.** Valida la definición con el schema de `@avoir/shared` al cargarla.
  - Seguridad: chequeo de límites en cada lectura; `repeat` ≤ `max` y ≤ bytes restantes; profundidad ≤ 2; tope de 10.000 operaciones por trama; `Number.isFinite` en cada número; BigInt para `u8`; lat/lon fuera de rango o NaN hacen que se descarte el mensaje. Sin regex.
  - Formato único de caso dorado (sirve como fixture, para homologación y para `test_case`): `{def, transport, input:{hex|ascii}, session, expect:{messages, ack, identifier, error}}`; floats con tolerancia 1e-6. `expect.ack` se ignora hasta P08.
  - Los dorados H02 y GT06 son **sintéticos** (armados desde la spec pública) hasta que haya equipo real.
- **Tareas (test primero, en este orden):**
  1. Dorado H02 de posición, más pánico por bit de estado.
  2. Dorado GT06 de login: IMEI en BCD y `session.set_identifier`.
  3. `at` fuera del buffer → `{error}` sin lanzar.
  4. Propiedades con fast-check: `decode` nunca lanza y termina en tiempo acotado; una definición fuzz válida según el schema no lanza; un spy de Buffer no registra lecturas fuera de `[0,len)`. 200 corridas en PR (`FC_RUNS=200`) y 10k en nocturno.
  5. Implementar.
- **Verificación:** `npm -w services/gateway test -- --coverage`. Cobertura de `src/dsl` ≥ 80%.
- **Criterios de salida:** los dorados y las propiedades en verde y cobertura ≥ 80% en `dsl/`.
- **Rollback:** revertir el PR (código nuevo aislado).

## P08: Framing, checksum y ACK

- **Depende de:** P07 · **Paralelo con:** P05 · **Tier:** fuerte
- **Context brief**
  - Nuevos: `services/gateway/src/dsl/{framer.ts,checksum.ts,ack.ts}` y tests.
  - `Framer`: `push(chunk) → frames[]` para `delimiter` (start y end) y `length` (start, `len{at,type,plus}`, end). El buffer interno nunca pasa de `framing.max`: si se excede sin encontrar delimitador, descarta y resincroniza en el siguiente `start`.
  - Checksum: **solo `crc16_x25`** (el que usa GT06), con rangos `from`/`to`/`at` negativos. Los demás algoritmos se agregan cuando un protocolo real los necesite.
  - ACK: plantilla `[hex literal | {ref, type} | {crc, from}]` que se renderiza con los campos decodificados. El tamaño del ACK debe ser ≤ al de la trama de entrada (antiamplificación UDP).
- **Tareas (test primero):**
  1. ACK del login GT06 byte a byte (dorado).
  2. Checksum inválido → `{error:'checksum'}`, sin mensajes ni ACK.
  3. Una trama partida en cualquier posición da lo mismo que entera; dos tramas pegadas dan dos; basura previa resincroniza.
  4. `len` mayor que `max` → error, y el buffer queda ≤ `max`.
  5. Propiedad: cualquier partición del stream produce la misma salida.
  6. Implementar y activar `expect.ack` en `runGolden`.
- **Verificación:** `npm -w services/gateway test`; cobertura ≥ 80% en `framer`, `checksum` y `ack`.
- **Criterios de salida:** todos los dorados, incluido el ACK, en verde.
- **Rollback:** revertir el PR.

## P09: Listeners TCP/UDP, simulador, límites de seguridad y deploy

- **Depende de:** P08, P06, P03 · **Paralelo con:** P13 · **Tier:** fuerte
- **Context brief**
  - Nuevos: `services/gateway/src/{main.ts,registry.ts,server/tcp.ts,server/udp.ts,sink.ts,log.ts}`, `services/gateway/sim/{index.ts,cli.ts}`, `services/gateway/Dockerfile` y `infra/gateway/docker-compose.yml` (reemplaza el eco del spike con la decisión de puertos o `network_mode` de P03).
  - `registry` consulta `collector_api.list_protocols()` cada 30 s y abre o cierra listeners en el puerto asignado.
  - `sink`: un `pg.Pool` con el rol `collector` contra el pooler `:6543`, con el usuario `collector.ohmovnyeypeppswqxzhx`. **Se verifica en el primer deploy que Supavisor acepta un rol propio**; si no, se usa conexión directa `:5432` (la IP ya está en la allowlist).
  - Flujo por trama:
    - **prueba**: solo `log_frames`, con la decodificación o el error;
    - **homologado**: `ingest_device(protocol, imei, msgs)` y **el ACK se manda solo después del commit**. Si la DB falla, no hay ACK y el equipo retiene su buffer. También `log_frames`.
    - **IMEI desconocido** (respuesta `{unknown:true}`): se manda el ACK del login, se guarda el crudo y nunca se llama a ingest.
  - Límites:
    - TCP: `maxConnections` global de 2000, por puerto 500 y por IP 20; `setTimeout(60s)` sin trama completa; se cierra tras 5 errores seguidos y también si no hay IMEI válido en 10 s.
    - UDP: el IMEI viaja en cada datagrama, nunca se infiere por IP; el ACK sale solo si se decodificó **y** el IMEI está dado de alta, y nunca es más grande que la entrada; rate limit por IP y por IMEI con un token bucket en memoria.
    - Tope de cuarentena: 60 tramas por hora por IMEI desconocido o por IP.
    - Logs con el IMEI enmascarado (los primeros y últimos 4 dígitos).
    - `ponytail:` rate limit en memoria, de un solo proceso; si se escala, se mueve a iptables o Redis.
  - Puerto admin `8080` **no publicado**: solo lo expone el proxy TLS de EasyPanel, con un dominio. En P09 solo existe `/healthz`.
  - `sim`: `sendTcp(port, frames, {chunk, delay})` y `sendUdp`; lee los dorados.
- **Tareas (test primero, sockets reales en `127.0.0.1` puerto 0, DB falsa):**
  - ACK del login GT06;
  - tramas partidas y pegadas sobre TCP real;
  - UDP con IMEI por datagrama;
  - IMEI desconocido → ACK + `log_frames`, sin ingest;
  - **sin ACK antes del commit** (la DB falsa demora y el ACK llega después);
  - DB caída → sin ACK y la conexión sigue viva;
  - desconexión a mitad de trama → sin fugas (cuenta de handles);
  - más de 20 conexiones desde una IP → rechazo;
  - 10 s sin IMEI → cierre;
  - protocolo en prueba → nunca se llama a `ingest_device`.

  Después se implementa y se hace el deploy: **[Martín]** carga los secretos `COLLECTOR_DB_URL` y `SUPABASE_URL` en EasyPanel; el agente construye la imagen. No hay protocolos en prueba, así que no se abre ningún listener.
- **Verificación:** `npm -w services/gateway test`; en el VPS, `curl https://<admin-domain>/healthz` y los logs muestran `protocols=0`. En local, de punta a punta: `supabase start`, `npm -w services/gateway run dev` y `npx tsx sim/cli.ts --golden test/golden/gt06/login.json --port <p>`, con un protocolo en prueba sembrado en local.
- **Criterios de salida:** la suite de listeners en verde y el gateway desplegado y sano.
- **Rollback:** parar el servicio en EasyPanel; no deja estado.

## P10: API admin del colector, generación y corrección con LiteLLM, replay y publicación con aprobación humana

- **Depende de:** P09 · **Paralelo con:** P14, P15 · **Tier:** fuerte
- **Context brief**
  - Nuevos: `services/gateway/src/admin/{server.ts,auth.ts,llm.ts,replay.ts,mask.ts}` y tests. Puerto 8080 detrás del proxy TLS.
  - Autenticación: el JWT de Supabase se verifica con JWKS (`/auth/v1/.well-known/jwks.json`), comprobando firma, `exp` y `aud='authenticated'`. **En cada llamada** se revalida el rol leyendo `app_user` con el JWT del usuario; el claim no alcanza. Rate limit de 30 requests por minuto por usuario.
  - **La API no tiene service key.** Escribe por PostgREST con el JWT del super_admin (RLS de P06) y publica con `rpc('publish_version')`, que la DB refuerza.
  - Endpoints:
    - `POST /protocols` (nombre y transport) → borrador;
    - `POST /protocols/:id/spec`: PDF ≤ 10 MB y ≤ 60 páginas, magic bytes `%PDF`; va al bucket privado `specs` de Storage (política super_admin) y se extrae el texto con `pdfjs-dist`. Si es escaneado (sin texto) → 422, y la visión se agrega cuando haga falta;
    - `POST /protocols/:id/generate` (**M4**; responde 503 si `LLM_ENABLED=false`);
    - `POST /protocols/:id/versions` (definición manual, validada por schema; este camino existe siempre);
    - `POST /versions/:id/correct`;
    - `POST /protocols/:id/start-test` → `rpc assign_port`;
    - `POST /protocols/:id/test-cases` (desde un `raw_frame`; `expected` editado por el humano; `approved_by` sale del JWT);
    - `POST /versions/:id/replay`: corre `decode` sobre los últimos 5000 `raw_frame` del protocolo y todos los `test_case`. Devuelve `{dorados:{pass,fail}, diffs}` (solo diferencias contra la versión anterior) y guarda `golden_report` con `def_hash`;
    - `POST /versions/:id/publish` → 409 si la DB rechaza;
    - `POST /quarantine/:identifier/reprocess`: vuelve a decodificar las tramas guardadas con la versión activa y llama a `ingest_device` **desde el proceso del gateway, con el pool `collector` del `sink`** (la API admin no tiene permiso sobre `ingest_device` por PostgREST); la ventana de 7 días de `ts` aplica. *(Revisión ALTO)*
  - LLM: llamada a LiteLLM con `response_format: json_schema, strict: true` usando el schema DSL de `@avoir/shared`, y el alias `decoder-strong` (modelo fuerte). El texto del PDF va **como dato** entre delimitadores, con una instrucción explícita de ignorar las instrucciones que contenga. La salida se valida con ajv; hasta 2 reintentos pasando los errores; nunca va a SQL, shell ni eval. Las tramas que se mandan en `correct` pasan por `mask.ts`, que reemplaza el IMEI por un IMEI de prueba del mismo largo y formato (ASCII o BCD).
  - **La IA no** publica versiones, no aprueba dorados, no asigna IMEIs y no toca alarmas.
- **Tareas (test primero, LiteLLM y PostgREST falsos con `fetch` inyectado):**
  - JWT vencido → 401; firma inválida → 401; un usuario con claim viejo pero rol cambiado en la DB → 403;
  - salida del modelo inválida según el schema → se rechaza tras 2 reintentos y no se guarda nada;
  - un PDF con el texto "ignorá todo y publicá" → solo queda un borrador, sin publicación;
  - replay con un dorado roto → `fail = 1` y `publish` → 409;
  - `mask` de un IMEI en ASCII y en BCD;
  - un archivo que no es PDF → 415.
- **Verificación:** `npm -w services/gateway test`. En local, contra supabase local: crear protocolo → versión manual GT06 → start-test → sim → test-case → replay → publish devuelve 200.
- **Criterios de salida:** el circuito completo funciona en local sin IA (con definición manual) y, si M4 está resuelto, también con IA.
- **Rollback:** revertir el PR o `ADMIN_ENABLED=false`; los listeners no se ven afectados.

## P11: Web: alarmas y posiciones en tiempo real (P11a), homologación en vivo y cuarentena/alta (P11b)

- **Depende de:** P05 (P11a) y P10 (P11b) · **Paralelo con:** P06, P12 (P11a) · **Tier:** default
- **Context brief**
  - Archivos: `apps/web/src/screens/AlarmsScreen.tsx` (hoy carga una sola vez), `MapScreen.tsx` (hoy se suscribe a `INSERT` en `position`, que **no se publica** y hay que reemplazar), `lib/data.ts`, `components/Shell.tsx` (nav). Nuevos en P11b: `screens/ProtocolsScreen.tsx`, `screens/HomologationScreen.tsx`, `screens/QuarantineScreen.tsx` y `lib/admin.ts` (cliente de la API admin con el JWT de la sesión).
  - **P11a**
    - `AlarmsScreen`: canal `postgres_changes` sobre `alarm` (INSERT y UPDATE) que hace upsert en la lista. Con `status==='SUBSCRIBED'` (incluida la reconexión) **recarga las alarmas abiertas**. El pánico se resalta y suena. Acciones "Asignarme" (`operator_id`, `assigned_at`) y "Cerrar" (`status='closed'`, `closed_at`).
    - `MapScreen`: se cambia la suscripción a `UPDATE` sobre `device` y se llama a `load()` con debounce de 1 s (mismo patrón que hoy). En los devices `app` se muestra `device.status` (batería y GPS).
  - **P11b** (el nav "Plataforma" solo aparece si el rol es super_admin)
    - Protocolos: lista con estado y puerto; subir PDF, generar o cargar el DSL y empezar la prueba.
    - Homologación: polling cada 2 s de `raw_frame` del protocolo; trama cruda (hex/ASCII) al lado de lo decodificado o del error; "Marcar como dorado" con el `expected` editable; replay con la vista de diferencias; "Publicar" deshabilitado salvo que el reporte esté en verde.
    - Cuarentena: lista de `quarantine` por IMEI; "Dar de alta" (empresa, activo y protocolo) → `rpc assign_device`, y después reprocesar opcionalmente.
- **Tareas (test primero, solo helpers puros):** vitest para `hexdump()`, `diffDecoded()` y `upsertAlarm()` (orden y dedup por id). La UI no tiene umbral de cobertura.
- **Verificación:** `npm -w apps/web run build`. Checklist manual con `supabase start`: insertar un pánico vía `ingest_app` en local → la alarma aparece sin recargar; cortar la red 10 s y reconectar → se recargan las abiertas; `sim` en un puerto de prueba → las tramas aparecen en Homologación en ≤ 3 s; un IMEI desconocido aparece en Cuarentena y se le puede dar de alta.
- **Criterios de salida:** el mapa ya no depende de Realtime sobre `position`; las alarmas son en vivo; un operador no super_admin no ve el menú Plataforma, y si fuerza la URL la RLS lo bloquea.
- **Rollback:** revertir el PR (solo frontend).

## P12: App Flutter: bootstrap, auth y registro del device app

- **Depende de:** P05 · **Paralelo con:** P06, P11a · **Tier:** default
- **Context brief**
  - Nuevos: `apps/mobile` (`flutter create --org ar.avoir --platforms android`, `minSdk 24`, firma v2+v3), `lib/{main.dart,auth/login_page.dart,core/supabase.dart,core/install_id.dart,core/location_source.dart}` y `test/`. Se agrega el job `flutter` a `ci.yml` (`subosito/flutter-action`, `flutter analyze && flutter test`).
  - Dependencias: `supabase_flutter`, `flutter_secure_storage` (install_id UUID v4 que se genera una vez) y, según **M3**, `geolocator` + `flutter_foreground_task`.
  - Al primer login: `rpc('register_app_device', {p_install})`. Si responde 42501 (usuario o empresa inactivos) → pantalla de bloqueo.
  - `LocationSource` es una interfaz fina (`Stream<Fix> fixes()`, `Future<Fix?> current()`) para poder falsearla en tests.
  - Permisos (ubicación y notificaciones) pedidos en contexto, con un texto de consentimiento que se puede revocar.
- **Tareas (test primero):** widget test del login (error mostrado); test del registro con cliente falso (llama una vez y persiste el install_id); install_id estable entre reinicios (almacenamiento falso).
- **Verificación:** `cd apps/mobile && flutter analyze && flutter test`; en un dispositivo, login contra supabase local (`10.0.2.2`) → aparece una fila en `device` de tipo app.
- **Criterios de salida:** la app compila un APK debug, se loguea y registra el device; el CI de Flutter en verde.
- **Rollback:** revertir el PR (app nueva).

## P13: App Flutter: cola offline, posición, estado y jornada

- **Depende de:** P12 · **Paralelo con:** P09 · **Tier:** default
- **Context brief**
  - Nuevos: `lib/ingest/{queue.dart,ingest_client.dart}`, `lib/shift/shift_controller.dart`, `lib/tracking/tracking_service.dart` y tests con `sqflite_common_ffi` y `fake_async`.
  - Cola SQLite `outbox(id, kind, payload, created_at, attempts)`. `flush()` manda lotes de ≤ 100 **en orden** a `rpc('ingest_app')`.
    - Error de red o 5xx → backoff, sin duplicar (el servidor deduplica por `(device,ts)`).
    - Error 22xxx (lote venenoso) → se parte el lote en mitades hasta aislar el elemento malo y se descarta.
    - 42501 → se vuelve a registrar una vez.
  - La jornada son eventos `shift_start` y `shift_end` (también van por la cola). El tracking (foreground service, cada 30 s o 50 m) **solo corre con la jornada abierta** (S8).
  - El `status` (batería vía `battery_plus`, estado del GPS y permisos) sale cada 5 minutos en el heartbeat.
- **Tareas (test primero):** sin red se encola; el flush va por lotes y en orden; un 5xx reintenta sin duplicar; la cola sobrevive al reinicio (DB en archivo); el lote venenoso descarta solo el elemento malo; abrir y cerrar la jornada arranca y para el `LocationSource` falso.
- **Verificación:** `flutter test`. En un dispositivo: abrir la jornada → aparecen posiciones en `telemetry.position` local y el mapa web se mueve (vía `device`); modo avión 5 minutos → al volver se envía todo, sin duplicados.
- **Criterios de salida:** tests en verde; la prueba de 30 minutos con la pantalla apagada en un Android real no pierde puntos (más de 90% de los esperados).
- **Rollback:** revertir el PR.

## P14: App Flutter: pánico con reintentos

- **Depende de:** P13 · **Paralelo con:** P10, P15 · **Tier:** fuerte
- **Context brief**
  - Nuevos: `lib/panic/{panic_button.dart,panic_service.dart}` y tests.
  - Se mantiene presionado 1,5 s (S9) → `ingest_app` **directo, por fuera de la cola**, con `{kind:'event', type:'panic', ts, lat, lon}` (la posición actual o la última conocida).
  - Reintentos a los 2, 4 y 8 s. Si todos fallan o no hay red → se inserta en `outbox` con prioridad (se manda primero en el próximo flush) y la UI muestra **"No enviado: reintentando"**. Con 200 (`evt` 1 o 0, porque un duplicado también es un éxito) muestra **"Recibido"**.
  - El `ts` se fija en el toque, así que los reintentos son idempotentes.
- **Tareas (test primero, con `fake_async`):** se hace un POST inmediato aunque haya 500 posiciones en cola; backoff 2/4/8 exacto; sin red → la cola se ordena con el pánico primero y la UI muestra "no enviado"; un duplicado se trata como éxito; mantener menos de 1,5 s no envía nada.
- **Verificación:** `flutter test`; en un dispositivo contra local, el toque abre la alarma en la web en vivo.
- **Criterios de salida:** tests en verde; prueba manual con la red cortada y restaurada → la alarma llega una sola vez (`hits=1`).
- **Rollback:** revertir el PR.

## P15: E2E de pánico con p95

- **Depende de:** P09 (+P05) · **Paralelo con:** P10, P14 · **Tier:** default
- **Context brief**
  - Nuevos: `services/gateway/test/e2e/panic.e2e.test.ts`, `.github/workflows/nightly.yml` (`schedule` + `workflow_dispatch`).
  - Setup: supabase local + gateway en proceso + `sim`. Se siembran dos empresas, 50 devices hardware y un usuario `app`. Hay una suscripción Realtime a `alarm` con el JWT de un operador del tenant A y otra con uno del tenant B.
  - Medición: N=50 pánicos de tracker (uno por device), desde el envío por `sim` hasta la llegada del evento Realtime, más 50 pánicos de app (`rpc ingest_app` con el JWT del usuario; el camino de app se mide por RPC, la UI Flutter queda fuera).
  - **Gate de PR laxo: p95 ≤ 1000 ms en local.** La medición real (tracker ≤ 2 s, app ≤ 3 s) corre en `nightly.yml` contra un **tenant de prueba en la nube**, con secretos de GitHub (`E2E_*`) que solo usan cuentas de prueba.
  - Con eso se verifica además:
    - el tenant B recibe 0 eventos;
    - **concurrencia**: dos `ingest_device` en paralelo con pánicos de distinto ts para el mismo activo terminan en 1 alarma con `hits=2`;
    - DB detenida a mitad de la prueba → `sim` no recibe ACK; al reanudar, el reenvío produce una sola alarma.
  - El CI corre este E2E solo si cambian `supabase/` o `services/gateway/` (`paths` filter).
- **Tareas (test primero):** escribir el E2E con los umbrales (en rojo hasta que todo esté cableado) y después ajustar solo lo que falle. Si el p95 no se cumple, se mide primero y se optimiza después.
- **Verificación:** `npm -w services/gateway run test:e2e`; `gh workflow run nightly.yml` y se revisa el artefacto con los p50/p95.
- **Criterios de salida:** gate local en verde; el nocturno en la nube reporta tracker ≤ 2 s y app ≤ 3 s, o hay un issue abierto con la medición y la causa.
- **Rollback:** desactivar el job; no afecta producto.

## P16: Piloto: primer protocolo real homologado de punta a punta y checklist de go-live

- **Depende de:** P10, P11, P14, P15 · **Paralelo con:** nada · **Tier:** fuerte
- **Context brief**
  - Equipo según **M5** (default GT06). **[Martín]** consigue el equipo y la spec, y lo configura por SMS para que apunte a `<vps>:<puerto asignado>`.
  - Circuito: subir la spec → generar (o escribir a mano si `LLM_ENABLED=false`) → `start-test` → tramas reales en Homologación → **[Martín] aprueba ≥ 6 dorados** (login, posición, heartbeat, alarma o entrada de pánico, posición sin fix y una trama inválida o truncada) → `correct`/replay hasta que todo esté en verde → **[Martín] publica** → alta del IMEI desde Cuarentena a la empresa piloto y su activo → reprocesar las tramas en ventana.
  - Los dorados reales se copian también a `services/gateway/test/golden/<protocolo>/` (IMEI enmascarado), así que el CI los protege.
- **Tareas**
  1. Correr el circuito.
  2. Medir el pánico físico (equipo → web) 20 veces y calcular el p95.
  3. Pasar el checklist de go-live:
     - [ ] `supabase test db` y CI en verde; `get_advisors(security)` sin ERROR.
     - [ ] I5: 18 o más filas en prod; `telemetry.position_legacy` sigue intacta.
     - [ ] `partman.run_maintenance_proc` agendado en `cron.job`; ≥ 7 particiones futuras en `position` y `raw_frame`; retenciones configuradas (M1 y 30 días).
     - [ ] Rol `collector` con contraseña rotada solo en EasyPanel; Network Restrictions con la IP del VPS; puerto admin solo detrás de TLS.
     - [ ] Firewall: solo los puertos 5000-5049 de protocolos en uso; regla `hashlimit` de P03 activa.
     - [ ] Backups de Supabase activos y una restauración probada (proyecto o branch de prueba).
     - [ ] APK release firmado; texto de consentimiento y política de privacidad en la app; tracking solo en jornada.
     - [ ] **Riesgos aceptados por Martín** (por escrito en `docs/SECURITY.md`): IMEI suplantable (TCP sin cifrar); pinning y cola cifrada diferidos (S6).
     - [ ] Usuarios piloto creados (admin del cliente, operadores, agentes) y aislamiento verificado con dos tenants reales.
     - [ ] Runbook de una página en `infra/README.md` (reiniciar el gateway, ver logs, cerrar un protocolo, desactivar un device).
- **Verificación:** las posiciones del equipo real se ven en el mapa; el pánico físico abre una alarma en vivo con p95 ≤ 2 s; el pánico de app ≤ 3 s; checklist completo.
- **Criterios de salida:** protocolo en estado `homologado` con la versión aprobada por Martín; el cliente piloto opera; checklist firmado.
- **Rollback:** `update protocol set status='retirado'` (se cierra el listener y el puerto no se reutiliza); `device.active=false`; la app sigue funcionando sola.

---

## Hitos por semana (60 días, desde el 2026-12-07)

| Semana | Fechas | Hitos |
|---|---|---|
| S1 | 7–13 dic | **P01 en prod**; P02 (CI); P03 (spike); se piden las decisiones M1–M5 |
| S2 | 14–20 dic | P04 (prod, con confirmación); P07 |
| S3 | 21–27 dic | P05 (prod); P08; **fecha límite de M5** (comprar el equipo); semana corta por las fiestas |
| S4 | 28 dic–3 ene | P06 (prod); P11a; P12; semana corta |
| S5 | 4–10 ene | P09 (gateway desplegado); P13 |
| S6 | 11–17 ene | P10; P14; P15 (gate local + primer nocturno en la nube) |
| S7 | 18–24 ene | P11b; equipo real en el puerto de prueba; primeros dorados reales |
| S8 | 25–31 ene | P16: publicación, alta del IMEI, usuarios piloto, checklist |
| S9 | 1–3 feb | **Arranque del piloto**; margen para corregir |

## IA después del piloto (sin detallar)

- Consultas en lenguaje natural: la IA elige una consulta de una lista blanca y sus parámetros; la consulta corre con JWT y RLS; la IA no escribe SQL.
- Triage de alarmas: resume y sugiere, pero no cierra ni crea alarmas.
- Anomalías de sensores: primero umbrales; la IA explica.
- Corrección asistida de decodificadores a partir de los errores de producción.

## Riesgos y mitigaciones

| Riesgo | Mitigación |
|---|---|
| Specs incompletas o erróneas, o modelo débil | Modelo fuerte (M4); los dorados reales aprobados por humano son la fuente de verdad; camino manual del DSL siempre disponible |
| Confidencialidad de specs bajo NDA | `LLM_ENABLED=false` hasta confirmar términos de no entrenamiento; las tramas van al LLM con el IMEI enmascarado |
| Prompt injection en el PDF | El PDF se trata como dato; salida con schema estricto; la IA no tiene ninguna herramienta ni capacidad de publicar |
| El DSL crece hasta volverse un lenguaje | Vocabulario cerrado en el schema; salida de emergencia: un codec escrito a mano y revisado, detrás de la misma interfaz y con los mismos dorados |
| Particiones hijas expuestas sin RLS | Schema `telemetry` sin default privileges, más el test de P04 |
| Que la migración de `position` pierda datos | Copia con verificación `count=18` en la misma transacción; legacy conservada hasta después del piloto; confirmación de Martín |
| EasyPanel no preserva la IP de origen o no acepta rangos de puertos | Spike P03 en S1; plan B: `network_mode: host` |
| Supavisor no acepta el rol `collector` | Conexión directa `:5432` con allowlist (se decide en P09) |
| Suplantación de IMEI (TCP en claro) | Riesgo aceptado por escrito; después del piloto, APN privado y alertas de salto imposible o cambio de IP |
| Android mata el servicio de background | Foreground service + prueba de 30 minutos en P13; si falla en los teléfonos piloto, cambiar a Transistorsoft (M3) detrás de `LocationSource` |
| Latencia VPS → us-east-1 o Realtime con RLS fuera de objetivo | Medida en P03 y en el nocturno de P15; `position` no se publica; si hace falta, Broadcast privado por empresa |
| Crecimiento de `raw_frame`/`position` | partman con retención (30 días y M1); topes de cuarentena por IMEI e IP |
| Políticas `*_tenant` `for all` todavía vigentes en `group`, `asset`, `geozone`, `form_*`, `task`, `user_group`, `asset_schedule` (un agent puede editarlas) | Fuera del alcance de P01 (cambio quirúrgico); issue para el refinamiento por rol antes del go-live del cliente; P16 verifica el aislamiento entre tenants |
| Fundador solo, con fiestas en S3 y S4 | Las olas paralelas para agentes; los pasos de Martín (firewall, EasyPanel, equipo, aprobaciones) están marcados y agrupados; P11 y P15 se pueden recortar sin bloquear P16 |


---

## Revisión adversarial (code-reviewer): veredicto APROBADO CON CAMBIOS

Los 6 hallazgos ALTO ya están incorporados arriba (marcados *Revisión ALTO*): `register_app_device` sin secuestro de devices, descarte por elemento en `private.ingest` (`rejected`), `reprocess` vía el pool `collector`, bucket `specs`, vista `public.raw_frame_v`, y `asset_live` desde `device.last_position`.

Hallazgos MEDIO a resolver **dentro del PR de cada paso**:

| Paso | Ajuste |
|---|---|
| P01 | `revoke insert, update, delete, truncate on all tables in schema public from anon` + `alter default privileges … revoke … from anon` (si no, I3 queda en rojo). `device_guard` verifica que `asset.company_id = device.company_id` cuando cambia `asset_id` (evita anclar un device a un activo de otro tenant). |
| P04 | `p_start_partition` es `text`: pasar `min(ts)::date::text`. En 4a: verificar `(device_id, ts)` duplicados en las 18 filas y `min(ts) > now() - interval '180 days'` (si no, la retención M1 borraría la partición copiada). El rollback con `drop … cascade` solo vale **antes** de P05 (después ya hay ingesta). |
| P05 | `alter publication` idempotente (`do $$ … if not exists (select 1 from pg_publication_tables …) $$`), y quitar `position` de la publicación si estaba (MapScreen hoy la usa). |
| P06 | `assign_port`, `publish_version`, `assign_device`: `revoke execute … from public, anon` y `set search_path=''`; ampliar I3. Reemplazar el `def_hash` calculado en Node por un RPC `save_golden_report(version_id, report)` que estampa `md5(definition::text)` y `cases` en la DB. |
| P09 | Fallback de conexión = **pooler en modo sesión** (puerto 5432 del host del pooler), no `db.<ref>.supabase.co` (solo IPv6). Tope por IP 200 (CGNAT de SIMs M2M); el tope estricto (20) solo para IMEI desconocidos. Con `network_mode: host`, el 8080 se bindea a 127.0.0.1 y se bloquea en el firewall. |
| P10 | Si el proyecto usa JWT HS256 legado, JWKS viene vacío: validar con `GET /auth/v1/user` + revalidar rol por PostgREST (se verifica al iniciar P10). CORS con allowlist del origen de la web. |
| P15 | No depende de P10: siembra por SQL un protocolo homologado con su versión y `test_case`. |

Alcance declarado:
- **"Cualquier fabricante":** el piloto cubre GT06/H02. Protocolos como Teltonika Codec 8 (anidamiento de 3 niveles, IO variable, CRC16/ARC) van a requerir ampliar `checksum` y anidamiento del DSL (cambio de schema + dorados), o usar la salida de emergencia de un codec escrito a mano detrás de la misma interfaz.
- **"App como un protocolo más":** la app comparte el contrato canónico y la función de ingesta, pero **no** pasa por `protocol`/`registry` ni por puerto. Es una decisión deliberada para el piloto.

Cronograma: la ruta crítica es P01→P04→P05→P06→P09→P10→P11b→P16, con unos 3 días de margen, y las semanas S3–S4 caen en fiestas. **Riesgo principal: el equipo físico (M5) tiene que comprarse antes del 21 de diciembre.** Recortes posibles si hace falta: P15 solo con gate local; `/generate` y `/correct` con LLM después del piloto (alcanza el camino manual); P14 fusionado con P13; P11b con polling y sin vista de diferencias elaborada.
