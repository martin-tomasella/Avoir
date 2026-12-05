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
| `GET /healthz` | — | — | `{ok:true}` |

Ambas rutas POST exigen `Authorization: Bearer <JWT Supabase>`.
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
