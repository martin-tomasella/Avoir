# Diseño (architect) — Colector con homologación de protocolos + App de campo

## 0. Cambios de esquema que bloquean el diseño
1. `device` tiene `unique(company_id, identifier)` → un IMEI podría existir en 2 empresas. Necesario: `unique(identifier) where kind='hardware'` global.
2. Falta vínculo usuario↔dispositivo de app: `device.user_id uuid references app_user`.
3. `alarm` sin `event_id`/`device_id` → no se traza el pánico ni se deduplica.
4. `position`/`event` sin dedup: `unique(device_id, ts)` y `unique(device_id, type, ts)` + `on conflict do nothing`.
5. Estado del equipo: `device.status jsonb`.
6. Menor: `asset_live` tiene `grant select to anon` (no filtra por RLS, pero revocar).

## 1. Componentes
- **Colector** (`services/gateway`, Node/TS, un proceso Docker sin estado): listeners TCP/UDP por protocolo en estado `prueba`/`homologado`; framing → intérprete genérico(def vigente) → ACK por plantilla → IMEI→device (caché) → `ingest_device()`. API admin (JWT super_admin) para generar/probar/re-ejecutar/publicar definiciones vía LiteLLM.
- **Supabase**: función `ingest()` = contrato canónico único; trigger event→alarm; Realtime publica `alarm`, `position`, `raw_frame`.
- **`services/ingest` se elimina** (lo hace la función SQL).
- **App Flutter**: protocolo `app` (sin puerto/decoder), llama `ingest_app()` por HTTPS con JWT.
- **Web**: pantallas de homologación (trama cruda vs decodificado en vivo), cuarentena, alarmas.

```
 Tracker X ──TCP/UDP :5003──┐
 Tracker Y ──TCP/UDP :5007──┤   COLECTOR (Node/TS)
                            ├─► framing → intérprete(def vN) → canónico ──┐
                            │   ACK ◄── tras commit                       │ rol pg `collector`
                            │   admin API ── LiteLLM (generar/corregir)   ▼
 App Flutter ──HTTPS+JWT────┼──────── rpc ingest_app() ──────► Supabase: ingest() → position/event
  (cola SQLite offline)     │                                  trigger → alarm · raw_frame · protocol_*
 Web React ◄──Realtime──────┴──────────────────────────────────
```

## 2. Contrato canónico (lote JSON)
```
{ kind:"position", ts, lat, lon, speed?, heading?, altitude?, satellites?, attributes? }
{ kind:"event",    ts, type, lat?, lon?, payload? }  // panic, shift_start, shift_end, sensor_temp, sensor_hum, power_cut, input
{ kind:"status",   ts, battery?, gps?, permissions?, charging? } // → device.status
```
- Colector: `ingest_device(identifier, msgs)` con rol pg dedicado `collector` (solo EXECUTE sobre esa función; sin service key).
- App: `ingest_app(msgs)` security definer; device sale de `auth.uid()`; el cliente nunca manda `company_id`.
- Ambas llaman a `ingest(device_id, msgs)`: valida, deduplica, inserta, actualiza `last_report_at`/`status`.
- La app NO pasa por el colector: ya tiene JWT+RLS; socket TCP en background es frágil. Contrato único igual.

## 3. Decodificador declarativo: DSL JSON propio, vocabulario cerrado
Nombres de tipos tipo Kaitai (`u1`,`u2be`,`s4le`,`bcd`,`str`). Kaitai descartado: genera código/compila, no cubre framing de stream, ACK, sesión (IMEI solo en login) ni ASCII por separadores.
Vocabulario: lectura `split`, `at/type`, `repeat`; transformaciones `mul`,`add`,`bit`,`enum`,`nmea`,`datetime`; condiciones `match`/`when` con `equals`/`prefix`. Sin expresiones, sin eval, sin regex (ReDoS). Validación por JSON Schema antes de guardar. `max_frame` obligatorio; chequeo de límites en cada lectura. UDP: IMEI en cada datagrama, nunca por IP de origen.

Ejemplo ASCII (tipo H02):
```json
{"transport":"tcp","encoding":"ascii",
 "framing":{"type":"delimiter","start":"*","end":"#","max":512},
 "messages":[{"match":{"field":2,"equals":"V1"},"split":",",
  "fields":{"imei":1,"time":3,"lat":5,"ns":6,"lon":7,"ew":8,"kn":9,"crs":10,"date":11,"st":12},
  "identifier":"imei",
  "out":{"kind":"position","ts":{"datetime":["date","time"],"fmt":"DDMMYYhhmmss","tz":"UTC"},
   "lat":{"nmea":"lat","hemi":"ns"},"lon":{"nmea":"lon","hemi":"ew"},
   "speed":{"from":"kn","mul":1.852},"heading":"crs"},
  "events":[{"type":"panic","when":{"hex":"st","bit":1,"eq":0}}]}]}
```
Ejemplo binario (tipo GT06):
```json
{"transport":"tcp","encoding":"binary",
 "framing":{"type":"length","start":"7878","len":{"at":2,"type":"u1","plus":5},"end":"0d0a","max":256},
 "checksum":{"algo":"crc16_x25","from":2,"to":-4,"at":-4},
 "messages":[
  {"match":{"at":3,"type":"u1","equals":1},
   "fields":{"imei":{"at":4,"type":"bcd","size":8},"serial":{"at":-6,"type":"u2be"}},
   "session":{"set_identifier":"imei"},
   "ack":["7878","05","01",{"ref":"serial","type":"u2be"},{"crc":"crc16_x25","from":2},"0d0a"]},
  {"match":{"at":3,"type":"u1","equals":18},
   "fields":{"lat":{"at":11,"type":"u4be","mul":5.5555556e-7},"lon":{"at":15,"type":"u4be","mul":5.5555556e-7},
             "spd":{"at":19,"type":"u1"},"cs":{"at":20,"type":"u2be"}},
   "out":{"kind":"position","speed":"spd","heading":{"from":"cs","mask":1023},
          "lat":{"from":"lat","neg_if":{"field":"cs","bit":10,"eq":0}}}}]}
```

## 4. Homologación: borrador → prueba → homologado → retirado
1. **Borrador**: PDF a Storage → texto (visión si escaneado) → LiteLLM → JSON; si no valida contra Schema, se rechaza/reintenta. Sin puerto.
2. **Prueba**: se asigna puerto; tramas solo a `raw_frame` (con decodificado o error), **nunca a tablas de clientes**. Web muestra en vivo crudo (hex/ASCII) vs decodificado. Operador marca **casos dorados** con salida esperada aprobada. La IA propone nueva versión; se re-ejecuta contra todas las tramas guardadas + dorados; se muestran solo diferencias.
3. **Homologado**: publicar exige 100% dorados en verde + aprobación humana. Versión inmutable (`protocol_version`); `protocol.active_version_id`. Correcciones = nueva versión por el mismo camino.
4. **Retirado**: se cierra el listener; puerto no reutilizable 90 días.
Tablas nuevas (solo super_admin): `protocol`, `protocol_version`, `test_case`, `raw_frame`. Cuarentena = vista sobre `raw_frame where device_id is null` agrupada por IMEI. Alta desde cuarentena: elegir empresa+activo crea `device`; tramas guardadas se pueden reprocesar.
IMEI desconocido: ACK del login (evita reintentos), guarda crudo, nunca `ingest`; rate limit por IP.

## 5. Puertos
Servicio EasyPanel tipo Compose con `ports: "5000-5049:5000-5049/tcp"` y `/udp`; mismo rango en firewall Hostinger. El colector consulta `protocol` cada 30 s y abre/cierra listeners. Al pasar a `prueba` se asigna el puerto libre más bajo. **Verificar en spike**: rangos en EasyPanel, `network_mode: host`.

## 6. Camino del pánico
- Tracker: recepción → decodificación → `ingest_device` → en la misma transacción `event` + trigger crea `alarm` (salvo una abierta del mismo tipo+activo en últimos 2 min) → commit → ACK (al-menos-una-vez; si Supabase cae, el equipo retiene su buffer) → Realtime → web.
- App: pánico por fuera de la cola de posiciones: POST inmediato, reintentos 2/4/8 s; sin red → cola + UI "no enviado".
- Objetivos p95: tracker ≤2 s servidor→web; app ≤3 s toque→web (con red). Web recarga alarmas abiertas al reconectar Realtime.

## 7. App Flutter
`flutter_background_geolocation` (Transistorsoft): background, cola SQLite, sync por lotes, heartbeat, renovación de token; body adaptado a `/rest/v1/rpc/ingest_app`. **Licencia paga en release Android** (confirmar costo). Alternativa: `geolocator` + foreground service + `sqflite` (más código). `status` en cada heartbeat. Jornada = eventos `shift_start`/`shift_end`.

## 8. IA
- Ahora: generar decodificadores desde PDF; proponer correcciones usando tramas reales.
- Post-piloto: consultas en lenguaje natural (elige consulta de lista blanca + parámetros; corre con JWT+RLS; no escribe SQL); triage de alarmas (resume/sugiere); anomalías de sensores (umbrales primero; IA explica).
- La IA NO: ejecuta código, publica versiones, asigna IMEIs, crea/cierra alarmas, decide si algo es pánico.

## 9. Lenguaje: Node/TS
Comparte tipos con web (`packages/shared`), interfaz Codec ya en TS, Buffer/JSON nativos. Go si >~5.000 conexiones o event-loop lag >50 ms; los casos dorados permiten portar.

## 10. ADRs
1. DSL JSON propio cerrado; ni Kaitai ni código generado por IA.
2. Colector Node sin estado; ACK tras commit.
3. Contrato único = `ingest()` SQL; app por RPC+JWT; colector con rol mínimo; se elimina `services/ingest`.
4. Rango fijo 5000-5049, un puerto por protocolo, sin reutilizar.
5. Alarmas por trigger en la misma transacción.
6. IMEI único global para hardware; desconocidos a cuarentena.
7. Publicar = dorados en verde + aprobación humana.

## 11. Riesgos
Specs incompletas/erróneas y modelos gratuitos débiles (usar modelo fuerte para esta tarea); confidencialidad de specs con proveedores gratuitos (NDA); DSL que crece hasta lenguaje (limitar; salida de emergencia: codec a mano revisado); suplantación de IMEI en TCP sin cifrar (APN privado a futuro; alertar cambio de IP origen/saltos imposibles); Android que mata procesos + licencia del plugin; pinning de clave pública; crecimiento de `raw_frame`/`position` (retención 30 días pg_cron); latencia VPS→us-east-1 y Realtime con RLS (medir).

## 12. Mínimo para el piloto
Migración 0004 (sección 0 + tablas de protocolos); `ingest()` + trigger de pánico; colector Node con intérprete y un protocolo real homologado punta a punta; web de homologación y cuarentena; app con posición, estado, jornada y pánico. IA de consultas/triage/anomalías después.
