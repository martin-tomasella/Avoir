# Device Gateway

Servicio de larga duración (EasyPanel/VPS) que recibe tramas del **hardware GPS** por su
**protocolo de aire** (TCP/UDP), las parsea y las normaliza al modelo común de Avoir.

## Por qué separado de la API
El hardware habla binario sobre sockets persistentes. Serverless (Vercel/Supabase Edge) no
sirve: no hay TCP crudo ni sesiones largas. El gateway corre como proceso Docker dedicado.

## Diseño pluggable (un codec por protocolo)
```
services/gateway/
  src/
    server/        listeners TCP/UDP (por puerto/protocolo)
    codecs/        un módulo por protocolo: teltonika/, queclink/, concox/, ...
    core/          interfaz Codec + modelo normalizado + registro de dispositivos
    sink/          publica a ingest (posición/evento normalizado)
  sim/             simulador de tramas para tests sin hardware
```

Agregar un protocolo nuevo = agregar un `codec` que implemente:

```ts
interface Codec {
  protocol: string;
  // decodifica un buffer entrante → mensajes normalizados (0..n)
  decode(buf: Buffer, ctx: ConnContext): DecodedMessage[];
  // respuesta/ack que el equipo espera (keep-alive, confirmaciones)
  ack?(msg: DecodedMessage): Buffer | null;
}

type DecodedMessage =
  | { kind: 'position'; identifier: string; ts: string; lat: number; lon: number;
      speed?: number; heading?: number; altitude?: number; satellites?: number;
      attributes?: Record<string, unknown> }   // IO: temp, entradas, batería
  | { kind: 'event'; identifier: string; ts: string; type: string;
      lat?: number; lon?: number; payload?: Record<string, unknown> };
```

`core` resuelve `identifier` → `device` (alta previa; allowlist), aplica company_id y
delega en `sink`. Los periféricos (sensor de temperatura, entradas digitales = pánico)
viajan en `attributes`/`payload` y se mapean a eventos/alarmas en la ingesta.

## Pendiente
- Specs de aire de cada equipo del piloto (las pasa Martín). Hasta entonces el gateway
  se desarrolla contra `sim/` con un codec de referencia.
- Decisión Node vs Go (spike con el primer protocolo real).

## Entrada de la app
Primera entrada implementada (`src/main.ts`, Node 22 sin dependencias, TS por type stripping).
El colector no tiene credenciales propias: reenvía el JWT del usuario a las RPCs de Supabase
(`supabase/migrations/0005_ingest.sql`), que autorizan y validan cada mensaje.

| Ruta | Body | RPC | Respuesta |
|---|---|---|---|
| `POST /v1/app/register` | `{"install": "<8-64>"}` | `register_app_device(p_install)` | `{device_id}` |
| `POST /v1/app/ingest` | `{"install", "msgs": [...]}` (≤500) | `ingest_app(p_install, p_msgs)` | `{received,pos,evt,rejected}` |
| `POST /v1/app/rpc/:name` | objeto de argumentos (≤256 KB) | `app_my_tasks`, `app_task_set_status`, `app_forms`, `app_submit_form` (allowlist; otro nombre → 404) | lo que devuelva la RPC |
| `GET /healthz` | — | — | `{ok, uptime_s, version, app:{requests,ok,errors,last_ok_at,last_error_at,last_error}, tcp:{listeners,connections}}` (CORS `*`, sin datos personales) |

Las rutas POST exigen `Authorization: Bearer <JWT Supabase>`.
Mensajes: `position {ts,lat,lon,speed?,heading?,altitude?,satellites?,attributes?}`,
`event {ts,type: panic|shift_start|shift_end|sensor_temp|sensor_hum|power_cut|input,lat?,lon?,payload?}`,
`status {ts,battery?,gps?,permissions?,charging?}` (cada uno con `kind`).

Errores: sin JWT 401 · JSON inválido / install / msgs mal formados 400 · body >256 KB 413 ·
rate limit 429 (120 req/min por IP, 60 por install, en memoria) · PostgREST 42501→403,
22023→400, otros 4xx pasan tal cual, 5xx/red→502.
Log: una línea JSON por request con `ms` (latencia app→colector→Supabase) e install enmascarado.

```bash
cp .env.example .env               # ajustar si hace falta
set -a; . ./.env; set +a; npm start
npm test                           # node:test con Supabase falso local
docker build -t avoir-gateway . && docker run --env-file .env -p 8080:8080 avoir-gateway
```

## Trackers por TCP/UDP (protocolos declarativos)
Cada protocolo es una **definición JSON del DSL** (`src/dsl.ts`), no código: se carga en
`protocol_version` (`supabase/migrations/0009_protocols.sql`) y el colector la lee de
`collector_api.list_protocols()` cada 30 s, abriendo un listener en su puerto (5000-5049).
Se activa con `COLLECTOR_DB_URL` (Postgres, rol `collector`); sin ella solo corre la entrada HTTP.

Homologación: `borrador` → `assign_port` (**prueba**: el colector solo guarda tramas en `raw_frame`)
→ casos dorados (`test_case`) → `save_golden_report` (estampa hash de la definición y cantidad de casos)
→ `publish_version` (exige `fail=0`, mismo hash y casos ≥1) → **homologado**: `ingest_device`
y ACK recién después del commit. IMEI desconocido: ACK de login, trama a `raw_frame` (vista `quarantine`)
y nunca ingesta; `assign_device` lo da de alta y lo saca de cuarentena.
Límites: 2000 conexiones (200 por IP), 60 s de inactividad, cierre a los 5 errores seguidos o sin IMEI
en 10 s, tramas ≤4096 bytes. UDP: ACK solo con IMEI conocido y nunca más grande que la entrada.

DSL (vocabulario cerrado, sin eval ni regex; ejemplos en `test/golden/defs/`):
- `framing`: `{type:"delimiter", start, end}` o `{type:"length", start, len_at, len_type, len_add, end?}` (bytes en hex).
- `encoding`: `binary` (campos `{at, type, len?}`, `at` negativo = desde el final) o `ascii` (`split` y campos `{idx}`; `idx` lista = concatenar).
- Tipos: `u1 s1 u2be u2le s2be s2le u4be u4le s4be s4le`, `bcd` (`digits` = últimos N), `str`, `hex` (en ascii: texto hex → número).
- `ops`: `mul`, `add`, `bit`, `mask`, `enum` (`_` = default), `nmea`, `datetime` (`"DDMMYYhhmmss"`, `hex:true`), `neg_if:{field, eq}`.
- `match` + `messages[].when`; `checksum` solo `crc16_x25`; `ack` plantilla `{hex|ascii:[literal, {field,type?}, {crc16_x25:desde}]}`;
  `session.set_identifier`; `emit` `position|event|status` (campos `_x` no se emiten; los no canónicos van a `attributes`/`payload`).

```bash
npm test                                                  # unit + dorados + propiedades + integración (sockets reales)
npm run sim -- tcp 127.0.0.1 5001 test/golden/gt06.json   # manda los dorados a un colector corriendo
```
Los dorados H02/GT06 son **sintéticos** (armados desde la documentación pública), no capturas de equipos reales.
