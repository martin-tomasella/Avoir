# Plan de features: FlotaVisor y Avoir (paridad con el mercado)

Origen: "Plan de paridad y réplica de servicios IoT" (21/12/2026). Este documento convierte cada fila **Falta** o **Parcial** de ese plan en una especificación que un agente puede implementar y que QA puede verificar sin preguntar.

Convenciones para los agentes (Kensei: Planner → Backend / Frontend → QA → Reviewer):

- **Repos**: FlotaVisor = `martin-tomasella/flotavisor` (Next.js + Supabase del proyecto Inteltech `sozzcbceponxgltsjrow`). Avoir = `martin-tomasella/Avoir`, rama **`piloto`** (web Vite en `apps/web`, app Flutter en `apps/mobile`, gateway TCP en `services/gateway`, Supabase `ohmovnyeypeppswqxzhx`). `main` de Avoir está desactualizada: no trabajar ahí.
- **Una feature = una rama + un PR** (`feat/<codigo>-<slug>`), con migración nueva (nunca editar una aplicada), RLS en toda tabla nueva y su prueba en `supabase/tests`.
- **Terminado** = se cumple cada criterio de aceptación en el entorno real, con evidencia (captura, consulta SQL o log) pegada en el PR.
- **No hacer sin Martín**: mandar mensajes a clientes reales, comprar servicios (Meta, HERE, Google), cambiar planes de facturación, borrar datos.
- Las piezas **NC-** (núcleo compartido) se construyen una sola vez y las consumen los dos productos. Van primero porque desbloquean la mitad de las features.

Orden de ejecución: NC-01 → NC-02 → FV-01 → AV-06 → AV-01 → NC-03 → NC-04 → AV-02/AV-03 → FV-04 → resto según prioridad.

---

## Núcleo compartido

### NC-01 · Central de avisos (WhatsApp + email)  — prioridad ALTA

**Problema.** FlotaVisor solo avisa por email (Resend, tabla `notifications`); Avoir no avisa a nadie; Theron Frío deja los avisos en cola (`aviso_pendiente`). En Argentina el cliente espera WhatsApp.

**Qué hace.**
1. Un único punto de entrada: webhook de n8n `POST /webhook/avisos` que recibe un evento normalizado:
   `{ producto: "flotavisor"|"avoir"|"theron-frio", tenant_id, tipo: "alarma"|"normalizacion"|"llegada"|"vencimiento"|"panico"|"reporte", severidad: 1-3, titulo, detalle, url?, unidad?|activo?, ocurrido_at, contactos?: [...] }`.
2. Resuelve destinatarios por tenant: tabla `contactos_aviso` en cada producto (nombre, canal `whatsapp|email`, destino, severidad_min, tipos[], horario_desde/hasta, activo). Si el evento trae `contactos`, se usan esos.
3. Envía por WhatsApp Cloud API con **plantillas aprobadas** (una por tipo: `alarma_iot`, `normalizacion_iot`, `panico`, `vencimiento`, `reporte_listo`), con fallback a email si WhatsApp falla o el contacto no tiene número.
4. Registra cada envío (producto, tenant, destino, plantilla, estado, error, message_id) en la tabla `notifications` del producto que lo originó, vía callback HTTP.
5. Antirrebote: el mismo `tenant+tipo+unidad` no se reenvía antes de 10 min salvo severidad 3 o pánico.
6. Respeta horario del contacto excepto severidad 3 y pánico.

**Datos.** `contactos_aviso` (por producto, RLS por tenant/company). En FlotaVisor se reutiliza `notifications` agregando `producto`, `message_id`. En Avoir se crea `notification` con la misma forma.

**Pantallas.** En cada producto, Configuración → Avisos: alta/baja/edición de contactos, prueba de envío ("Enviar mensaje de prueba"), historial de los últimos 100 envíos con estado.

**Criterios de aceptación.**
- Una alarma de Theron Frío, una regla de velocidad de FlotaVisor y un pánico de Avoir llegan al mismo número de WhatsApp en menos de 60 s, cada uno con su plantilla.
- Con el número inválido, el aviso sale por email y el historial muestra "WhatsApp falló → email enviado".
- Dos alarmas iguales en 5 min generan un solo mensaje.

**Fuera de alcance.** Conversación bidireccional (responder "OK" para reconocer) queda para v2.

**Depende de.** Número de WhatsApp Business verificado y plantillas aprobadas en Meta (**acción de Martín**: dar acceso al Business Manager). Mientras tanto se implementa y prueba con el número de prueba de Meta.

**Agentes.** Backend (n8n + migraciones), Frontend (pantalla de contactos), QA.

---

### NC-02 · API pública con claves y webhooks salientes — prioridad ALTA

**Problema.** Ningún producto deja que el cliente integre su ERP/TMS. Geotab y Samsara venden eso como base.

**Qué hace.**
1. **Claves de API por cliente**: tabla `api_keys` (tenant, nombre, prefijo visible `fv_live_xxxx`, hash sha256, scopes[], creada_por, último_uso, revocada). La clave completa se muestra una sola vez.
2. **Endpoints de lectura** (Edge Function `api-v1`, autenticación `Authorization: Bearer <clave>`):
   - FlotaVisor: `GET /v1/units`, `GET /v1/positions/last`, `GET /v1/positions?unit=&from=&to=` (máx. 7 días, paginado por cursor), `GET /v1/alerts?since=`, `GET /v1/trips?from=&to=`.
   - Avoir: `GET /v1/assets`, `GET /v1/positions/last`, `GET /v1/visits?day=`, `GET /v1/tasks?status=`, `GET /v1/alarms?since=`, `GET /v1/form-submissions?since=`.
3. **Webhooks salientes**: tabla `webhook_subscriptions` (tenant, url https, eventos[], secreto, activo) y `webhook_deliveries` (evento, payload, intento, estado, respuesta). Firma HMAC-SHA256 en el header `X-Signature`. Reintentos 1 min / 5 min / 30 min / 2 h; después, desactivar y avisar por NC-01.
4. Límite de uso: 60 req/min por clave (respuesta 429 con `Retry-After`).
5. Documentación OpenAPI servida en `/v1/openapi.json` y una página "Integraciones" con ejemplos curl.

**Pantallas.** Configuración → Integraciones: crear/revocar claves, crear suscripciones, ver últimas 50 entregas con código de respuesta y botón "Reenviar".

**Criterios de aceptación.**
- Con una clave del cliente A, `GET /v1/positions/last` devuelve solo unidades de A; con la de B, solo las de B; con una revocada, 401.
- Una alarma nueva dispara un POST firmado a `webhook.site`; la firma valida con el secreto mostrado.
- Un endpoint caído recibe 4 reintentos y luego la suscripción queda inactiva con aviso.

**Agentes.** Backend, Frontend, QA (prueba de aislamiento entre tenants obligatoria).

---

### NC-03 · Links públicos de seguimiento (ETA) — prioridad MEDIA

**Problema.** FlotaVisor tiene `share_links` (token + vencimiento por unidad). Avoir no tiene nada para el cliente final.

**Qué hace.** Generalizar a un link por **entrega o visita**: el cliente final abre `/s/<token>` sin login y ve: nombre del técnico/chofer (sin apellido), mapa con su posición actualizada cada 30 s, ETA calculada con NC-04, estado (en camino / llegó / finalizado) y, al finalizar, el comprobante (foto/firma si existe). El link vence solo al finalizar + 2 h, o en la fecha `expires_at`.

**Datos.** Avoir: `share_link` (company_id, visit_id, token, expires_at, revoked). FlotaVisor: agregar `delivery_id` opcional a `share_links`. Lectura pública por función `security definer` que recibe el token y devuelve solo esos campos (nunca abrir la tabla a anon).

**Criterios de aceptación.**
- Desde una visita de Avoir se genera el link, se manda por NC-01 al teléfono del cliente y abre en un celular sin sesión.
- Con el link vencido aparece "Este seguimiento terminó" y no se expone ninguna posición.
- La consulta anon con un token inventado no devuelve datos.

**Agentes.** Backend, Frontend.

---

### NC-04 · Servicio de ruteo propio (OSRM + tránsito) — prioridad MEDIA

**Problema.** FlotaVisor (`fv-route-plan`) usa OSRM público con un factor de tránsito por día/hora. El servidor público no tiene SLA y Avoir no tiene ruteo.

**Qué hace.**
1. OSRM propio en EasyPanel con el extracto de Argentina (Geofabrik), perfil auto, actualización mensual automática.
2. `fv-route-plan` pasa a usar `OSRM_URL` (variable) en vez del público.
3. Endpoint común `POST /route/optimize`: recibe origen, paradas con ventanas horarias y duración de servicio, capacidad del vehículo; devuelve orden óptimo, horarios estimados y polilínea. Lo usan FlotaVisor (reparto) y Avoir (visitas).
4. Opcional detrás de bandera: ETA con tránsito real (HERE o TomTom) para el cálculo de llegada de NC-03. **No contratar sin Martín.**

**Criterios de aceptación.** Ruteo de 25 paradas en < 3 s contra el OSRM propio; mismo resultado que hoy en FlotaVisor ±5 % de distancia total.

**Agentes.** Backend (infra EasyPanel + función).

---

## FlotaVisor

### FV-01 · Fuente de datos propia: conector al gateway de Avoir — prioridad ALTA (Falta #13)

**Problema.** FlotaVisor depende 100 % de la API de Ubicaly (ERICTECH). Objetivo de largo plazo: colector propio.

**Qué hace.**
1. Nueva clase `AvoirConnector implements Connector` en `supabase/functions/_shared/connectors.ts`, junto a `UbicalyConnector`.
   - `listUnits()`: equipos del company de Avoir vinculado (tabla `device` + `asset`).
   - `getLastPositions()`: última `position` por equipo.
   - `getHistory()`: `position` entre fechas.
   - `getEvents(since)`: tabla `event` de Avoir (ignición, pánico, corte de alimentación) mapeada a `SourceEvent.kind` que ya entiende el motor de reglas (`panic`, `power_cut`, etc.).
   - `sendCommand()`: sigue sin soporte (lanza error explícito).
2. Comunicación entre proyectos por HTTP: Edge Function `export-positions` en Avoir con clave de servicio propia por data source (FlotaVisor no lee la base de Avoir directo).
3. `data_sources` de FlotaVisor gana `kind = 'avoir'` con `config {company_id, api_url}`; `fv-ingest` elige el conector por `kind`.
4. Una unidad puede migrar de Ubicaly a Avoir sin perder historial: se conserva `units.id`, se cambia `external_id` y `data_source_id`.
5. Atributos CAN/IO de Teltonika (`attrs`) pasan tal cual para FV-07 y FV-09.

**Criterios de aceptación.** Un FMC130 que entra por el gateway de Avoir aparece en el mapa de FlotaVisor sin pasar por Ubicaly, con < 60 s de demora, y dispara una regla de velocidad configurada a 20 km/h en una prueba de manejo.

**Depende de.** Acceso a la organización Supabase de Inteltech (o la clave del proyecto `sozzcbceponxgltsjrow`) — **acción de Martín**.

**Agentes.** Backend, QA.

---

### FV-02 · Avisos por WhatsApp — prioridad ALTA (Falta #16)

**Qué hace.** Conectar el motor de reglas (`rules` → `alerts`) a NC-01: cada `alert` nueva genera el evento normalizado; las alertas de severidad configurable por regla (`rules.params.severidad`, default 2). En la pantalla de cada regla, selector "Avisar a" con los contactos de NC-01. El resumen diario por email que ya existe suma opción WhatsApp ("resumen_diario" a las 8:00).

**Criterios de aceptación.** Regla de pánico de una unidad de prueba → WhatsApp al supervisor < 60 s; regla con "solo email" no manda WhatsApp.

**Depende de.** NC-01. **Agentes.** Backend, Frontend.

---

### FV-03 · API pública y webhooks — prioridad ALTA (Falta #17)

Implementación de NC-02 con los endpoints de FlotaVisor listados allí, más eventos de webhook: `alert.created`, `trip.finished`, `delivery.completed`, `geofence.enter`, `geofence.exit`. **Depende de** NC-02.

---

### FV-04 · App del conductor (sobre la app de Avoir) — prioridad ALTA (Falta #14)

**Problema.** Samsara Driver y Motive venden la app del chofer; FlotaVisor no tiene app.

**Qué hace.** No es una app nueva: la app Flutter de Avoir gana un **modo conductor** cuando el usuario está vinculado a un `drivers.user_id` de FlotaVisor.
1. **Inicio de turno**: elegir unidad (o escanear QR pegado en el vehículo) → crea `driver_assignments` (identificación del conductor, resuelve parte de #19).
2. **Inspección pre-viaje** (checklist configurable por empresa: luces, neumáticos, frenos, documentación, nivel de aceite; cada ítem OK / Observación con foto obligatoria). Si hay ítem crítico en falla, alerta "Unidad no apta" al supervisor (NC-01).
3. **Entregas del día** (de `deliveries`): lista ordenada por la ruta de `fv-route-plan`, navegación externa (Google Maps/Waze), botón "Llegué", comprobante con **foto + firma + nombre de quien recibe**, motivo si no se entregó (cerrado, rechazo, dirección errónea).
4. **Mensajes** con el despacho (reutilizar `message` de Avoir).
5. Todo funciona offline (SQLite) y sincroniza al recuperar señal.

**Datos.** FlotaVisor: `inspections` (unit, driver, items jsonb, fotos[], resultado), columnas `proof_photo`, `proof_signature`, `received_by`, `failure_reason` en `deliveries`. Fotos en Storage con RLS por tenant.

**Criterios de aceptación.** Un chofer inicia turno escaneando el QR, completa la inspección con una falla crítica (llega el aviso), entrega 3 paradas offline y, al volver la señal, el panel de FlotaVisor muestra las 3 con foto y firma.

**Depende de.** FV-01 (para que la unidad sea la misma) y AV-11. **Agentes.** Frontend (Flutter), Backend, QA.

---

### FV-05 · Despacho con tránsito en vivo — prioridad MEDIA (Parcial #5)

**Qué hace.** `fv-route-plan` usa NC-04 (OSRM propio). Se agrega recálculo: si una unidad acumula > 15 min de atraso sobre el horario estimado, se recalcula la ruta restante y se avisa al despachante con el nuevo ETA. Tránsito real (HERE/TomTom) solo con bandera y aprobación de Martín.

**Criterios de aceptación.** Atraso simulado de 20 min → recálculo automático y aviso; los links NC-03 de los clientes siguientes actualizan su ETA.

**Depende de.** NC-04, NC-03.

---

### FV-06 · Combustible: cargas, sensor y robo — prioridad MEDIA (Parcial #8)

**Qué hace.**
1. **Carga de tickets**: el chofer (FV-04) o el administrativo carga litros, importe, estación, odómetro y foto del ticket. Se calcula rendimiento real (km/l) entre cargas por unidad.
2. **Desvío de consumo**: compara rendimiento real contra el estimado actual y el histórico de la unidad; desvío > 20 % → hallazgo explicado en el Copiloto.
3. **Sensor de tanque / CAN** (cuando hay datos propios por FV-01): nivel de combustible como serie; detección de **caída brusca** (> 8 % en < 10 min con motor apagado) = posible robo → alerta.
4. Reporte mensual de combustible por unidad y por chofer (litros, $, km/l, desvío).

**Datos.** `fuel_entries` (tenant, unit, driver, at, liters, amount, odo_km, station, photo), vista `fuel_efficiency`.

**Criterios de aceptación.** Con 3 cargas cargadas, la unidad muestra km/l real; una caída simulada de nivel con motor apagado genera la alerta "posible robo de combustible".

**Depende de.** FV-01 para el punto 3; lo demás no.

---

### FV-07 · Diagnóstico de motor (códigos de falla) — prioridad MEDIA (Parcial #9)

**Qué hace.** Con datos propios (FV-01), leer de `attrs` de Teltonika los IO de DTC/OBD (cantidad de códigos, MIL encendida, temperatura de motor, RPM, nivel de aceite si viene). Nueva regla `engine_fault` (MIL encendida o código nuevo) y ficha de unidad con los códigos activos y su descripción en español (tabla `dtc_codes` con los códigos SAE genéricos P0xxx). Abre automáticamente una orden en Mantenimiento si el código es severo.

**Criterios de aceptación.** Un FMC130 con un DTC simulado genera alerta, muestra el código y su descripción, y crea la orden de mantenimiento.

**Depende de.** FV-01.

---

### FV-08 · Temperatura de reefers (integración con Theron Frío) — prioridad BAJA (Falta #18)

**Qué hace.** Vincular una unidad de FlotaVisor con un sensor de Theron Frío (por patente o código). La ficha de la unidad muestra temperatura actual y la banda; una alarma de temperatura del camión aparece como alerta de FlotaVisor y en el reporte del viaje (temperatura durante el viaje = evidencia de cadena de frío para el cliente). Integración por la API de Theron Frío (RPC `cumplimiento` y lecturas) con una clave de servicio.

**Criterios de aceptación.** Viaje de prueba con excursión térmica → la alerta aparece en FlotaVisor y el reporte del viaje incluye el gráfico de temperatura.

---

### FV-09 · Identificación del conductor (iButton / RFID / app) — prioridad MEDIA (Parcial #19)

**Qué hace.** Tres formas, en este orden: (a) login en la app (FV-04), (b) iButton/RFID leído por el Teltonika (IO 78) que llega por FV-01 → tabla `driver_keys` (driver, key_id), (c) asignación manual que ya existe. Regla nueva `unidentified_driving`: unidad en movimiento > 5 min sin conductor identificado → alerta. El ranking de conductores pasa a usar la identificación real.

**Criterios de aceptación.** Pasar un iButton registrado asigna el conductor en < 60 s; manejar sin identificarse genera la alerta.

**Depende de.** FV-01 (para b), FV-04 (para a).

---

### Diferidas (no implementar todavía)

- **FV-10 Videotelemática ADAS/DSM** (#15): servicio R3, Fase 3. Requiere servidor de video JT/T 1078 en EasyPanel y clips en S3.
- **FV-11 Vehículos eléctricos** (#20): baja demanda en Argentina; solo leer SoC y autonomía si el equipo lo informa.
- **ELD / horas de servicio** (#21): no aplica (norma de EE. UU.).

---

## Avoir

### AV-01 · Hombre solo: check-in temporizado y detección de caída — prioridad ALTA (Parcial #4)

**Problema.** Avoir tiene botón de pánico, pero el trabajador solo (vigilancia, mantenimiento, campo) necesita que el sistema detecte cuando **no** puede apretar el botón.

**Qué hace.**
1. **Check-in temporizado**: el supervisor define por grupo o persona un intervalo (15–120 min) y horario. La app pide "¿Estás bien?" con vibración y sonido; si no responde en 2 min, pre-alarma local fuerte; si no responde en 3 min más, **alarma "Hombre solo sin respuesta"** con última posición.
2. **Detección de caída** con el acelerómetro: pico > 2,5 g seguido de quietud > 30 s → misma secuencia de confirmación. Sensibilidad configurable; se puede desactivar por persona.
3. **Pánico silencioso**: 3 pulsaciones del botón de encendido (Android) o botón en pantalla bloqueada → alarma sin sonido en el teléfono.
4. Toda alarma va a NC-01 (severidad 3, ignora horario) y a la pantalla de alarmas de la web con posición, batería y hora del último contacto. El supervisor la **reconoce** y la **cierra** con comentario (tabla `event_review` existente).
5. Funciona en segundo plano y con pantalla apagada (servicio foreground ya existente en `tracker.dart`/`service.dart`).

**Datos.** `lone_worker_policy` (company, group/user, intervalo, horario, fall_detection bool, sensibilidad), tipos nuevos en `alarm`: `lone_worker_timeout`, `fall_detected`, `silent_panic`.

**Criterios de aceptación.**
- Con intervalo de 15 min y sin respuesta, la alarma llega al supervisor (WhatsApp + web) en ≤ 5 min 30 s después del aviso.
- Una caída simulada (dejar caer el teléfono sobre un colchón) dispara la confirmación; responder "Estoy bien" la cancela sin alarma.
- Con la app en segundo plano y pantalla apagada 1 h, el check-in sigue funcionando (prueba en Android 13+).

**Agentes.** Frontend (Flutter), Backend, QA.

---

### AV-02 · Ruteo de visitas del día — prioridad ALTA (Falta #10)

**Qué hace.** En la web, Planificación del día: el supervisor elige técnico y fecha; el sistema toma las `visit`/`task` pendientes con dirección y ventana horaria, llama a NC-04 y propone el orden con horarios estimados y km totales. El supervisor puede arrastrar para reordenar (recalcula), y al "Publicar" la app del técnico recibe la lista ordenada con navegación. Opción "Repartir entre técnicos" (asignación automática por cercanía y carga).

**Datos.** `visit` suma `route_order`, `eta`, `route_plan_id`; tabla `route_plan` (company, user, day, km, minutos, polilínea, publicado_at).

**Criterios de aceptación.** 12 visitas de prueba se ordenan en < 5 s; publicar las hace aparecer ordenadas en la app; reordenar a mano actualiza ETA.

**Depende de.** NC-04.

---

### AV-03 · Aviso al cliente final y ETA — prioridad MEDIA (Falta #11)

**Qué hace.** Al pasar una visita a "en camino" (manual o automático al salir de la visita anterior), se envía al contacto del `client` un WhatsApp (NC-01) con el link de seguimiento (NC-03) y la ETA. Al llegar (geozona de 100 m alrededor de la dirección), segundo mensaje "llegó". Al finalizar, opcionalmente, encuesta de satisfacción de 1 a 5 que se guarda en la visita.

**Criterios de aceptación.** Recorrido de prueba: el cliente recibe "en camino", "llegó" y la encuesta; la nota queda en la visita.

**Depende de.** NC-01, NC-03, AV-02.

---

### AV-04 · Rondas con NFC o QR — prioridad MEDIA (Falta #12)

**Qué hace.** Para vigilancia, limpieza y mantenimiento:
1. El admin define **rondas**: lista ordenada de `control_point` (ya existe la tabla) con su tag NFC o QR impreso desde la web (PDF de etiquetas), frecuencia (cada 2 h, por turno) y tolerancia.
2. En la app, "Iniciar ronda": el vigilador marca cada punto acercando el teléfono al NFC o escaneando el QR; puede adjuntar foto y novedad. Valida que el GPS esté a < 50 m del punto (anti-fraude) y que el tag sea el del punto.
3. Alertas: punto salteado, ronda no iniciada en horario, ronda incompleta al vencer la tolerancia.
4. Reporte de cumplimiento de rondas por sitio / persona / período, exportable a PDF.

**Datos.** `patrol` (company, nombre, puntos ordenados, frecuencia, tolerancia), `patrol_run` (patrol, user, inicio, fin, estado), `patrol_check` (run, control_point, at, lat, lng, método nfc/qr, foto, nota). Columna `tag_uid` en `control_point`.

**Criterios de aceptación.** Ronda de 5 puntos: marcar 4 y saltear 1 genera la alerta de punto salteado; escanear un QR a 300 m del punto lo rechaza; el reporte muestra 80 % de cumplimiento.

**Agentes.** Frontend (Flutter + web), Backend, QA.

---

### AV-05 · Tags BLE para activos — prioridad BAJA, Fase 2 (Falta #13)

**Qué hace.** Inventario de activos (herramientas, contenedores, equipos) con beacon BLE: la app de cualquier técnico detecta los tags cercanos en segundo plano y reporta "visto en <posición> a <hora>"; gateways BLE fijos opcionales en depósitos. Pantalla de activos con última vez visto, quién lo vio y alerta si un activo crítico no se ve en N días o sale de su geozona.

**Datos.** `asset` existente + `ble_tag` (asset, mac/uuid), `asset_sighting` (asset, by_user|by_device, at, lat, lng, rssi).

**Criterios de aceptación.** Un beacon de prueba es detectado por la app y aparece en el mapa; apagarlo 2 días genera la alerta.

---

### AV-06 · Copiloto de IA operativo — prioridad ALTA (Parcial #14)

**Estado.** `flota-copiloto` está desplegado (Edge Function con verify_jwt) y la RPC `flota_resumen(desde, hasta)` funciona, pero faltan los secretos `LLM_GATEWAY_URL` y `LLM_GATEWAY_KEY`.

**Qué hace.**
1. Cargar los secretos apuntando al gateway LiteLLM compartido (EasyPanel).
2. Pantalla "Copiloto" en la web: preguntas en español ("¿Quién recorrió más km esta semana?", "¿Qué visitas quedaron sin cerrar ayer?") respondidas con datos reales vía RPCs de solo lectura acotadas a la company del usuario.
3. Resumen automático diario por empresa (km, jornadas, visitas hechas vs. planificadas, alarmas) enviado por NC-01.
4. Filtrar valores imposibles antes de dar respuestas (ej. velocidad 184,7 km/h por salto de GPS: descartar puntos con aceleración imposible).

**Criterios de aceptación.** Tres preguntas de prueba responden con números que coinciden con una consulta SQL directa; el resumen diario llega a las 8:00.

**Depende de.** URL y clave del gateway LLM (**acción de Martín** si no están en EasyPanel).

---

### AV-07 · Reportes programados — prioridad MEDIA (Parcial #15)

**Qué hace.** Desde la pantalla de reportes, "Programar": elegir reporte (jornadas, visitas, km, formularios, rondas), filtros, frecuencia (diaria/semanal/mensual, hora) y destinatarios. Se genera PDF y XLSX y se envía por email o WhatsApp (link de descarga firmado, 7 días). Historial de envíos.

**Datos.** `report_schedule` (company, tipo, filtros jsonb, cron, destinatarios[], formato[]), `report_run` (schedule, at, archivo, estado).

**Criterios de aceptación.** Reporte semanal programado para el lunes 8:00 llega con PDF y XLSX correctos y coincide con la pantalla.

**Depende de.** NC-01 para WhatsApp.

---

### AV-08 · API pública y webhooks — prioridad ALTA (Falta #16)

Implementación de NC-02 con los endpoints de Avoir listados allí, más eventos: `visit.completed`, `form.submitted`, `alarm.created`, `workday.started`, `workday.ended`. **Depende de** NC-02.

---

### AV-09 · White-label para revendedores — prioridad BAJA (Falta #17)

**Qué hace.** Por `company` revendedora: logo, colores (variables CSS del tema), nombre del producto, dominio propio (CNAME) y remitente de emails. La app móvil toma logo y colores al iniciar sesión (no requiere publicar una app por cliente). Sub-empresas del revendedor heredan su marca.

**Datos.** `company` suma `branding jsonb` (logo_url, colores, nombre, dominio).

**Criterios de aceptación.** Un revendedor de prueba entra por su dominio y ve su logo y colores en web y app; otro cliente sigue viendo Avoir.

---

### AV-10 · Avisos por WhatsApp — prioridad ALTA (Falta #18)

Conectar pánico, hombre solo (AV-01), alarmas de geozona, jornada no iniciada y formularios críticos a NC-01, con la misma pantalla de contactos. **Depende de** NC-01.

---

### AV-11 · Comprobante con foto y firma verificable — prioridad MEDIA (Cubierto con verificación pendiente #7)

**Qué hace.** Verificar y completar que los formularios offline guarden foto y firma como evidencia: hora y posición GPS estampadas en la foto, firma como imagen vectorial, hash del envío para detectar modificaciones, y PDF del comprobante descargable desde la visita (y desde el link NC-03 para el cliente).

**Criterios de aceptación.** Un formulario con foto y firma completado offline sincroniza, genera el PDF con hora/posición, y alterar la fila en la base hace que el PDF marque "comprobante modificado".

---

## Estado de Avoir al 30/12/2026

| Código | Estado | Falta para darla por terminada |
|---|---|---|
| NC-01 | En producción, con entrada HTTP para otros productos (`POST /v1/notifications`) | Cargar un contacto y las claves de WhatsApp y email. Crear las claves con permiso de avisos para Theron y FlotaVisor |
| NC-02 / AV-08 | Terminada | — |
| AV-06 | En producción | Levantar el gateway de IA (hoy responde 503) y cargar `LLM_GATEWAY_KEY`; tres preguntas de prueba |
| AV-01 | En producción | Prueba en un teléfono: caída, botón de encendido, 1 h con pantalla apagada |
| NC-03 | En producción | Un recorrido real |
| NC-04 | Hecha; mapa publicado en el release `osrm-argentina` | Desplegar `infra/osrm` en EasyPanel y cargar `OSRM_URL` |
| AV-02 | En producción | Medir con 12 visitas cargadas |
| AV-03 | En producción, apagada por defecto | Claves de NC-01, plantillas `visita_*` y activarla por empresa |
| AV-10 | En producción | Claves de NC-01 |
| AV-07 | En producción, con filtro por persona o grupo | Clave de email |
| AV-04 | En producción | Foto por punto: espera la cámara que se arma para los formularios del pliego |
| AV-11 | La hace la sesión del pliego (foto y firma en formularios) | — |
| AV-05 | En producción: en el mapa y con alarma fuera de geozona | Prueba con un beacon físico |
| AV-09 | En producción: app, login por dominio, subempresas y remitente de email | Prueba en un teléfono con la marca de una empresa |

Diferencias con el plan: NC-01 vive en Supabase (`private.notify`) y no en n8n; OSRM se procesa en GitHub Actions y no en el VPS.
Configuración de secretos: `supabase/README.md`.

---

## Seguimiento

Cada feature queda registrada para Alfred como paso pendiente de su unidad (FlotaVisor / Avoir) con código, prioridad, dependencias y criterio de terminado. Alfred:

1. Despacha a Kensei (Planner) las que no tienen dependencias abiertas, en el orden de arriba.
2. Marca "bloqueada" las que esperan una acción de Martín (acceso a Inteltech, WhatsApp Business, clave del gateway LLM) y las incluye en el resumen de la mañana.
3. Al cerrar un PR, QA pega la evidencia de cada criterio; Alfred pasa el paso a "hecha" solo con esa evidencia.

### Acciones que necesitan a Martín

| Acción | Desbloquea |
|---|---|
| Acceso a la organización Supabase de Inteltech (FlotaVisor) | FV-01 a FV-09 (todo lo que toca la base de FlotaVisor) |
| WhatsApp Business: número verificado + acceso al Business Manager para aprobar plantillas | NC-01, FV-02, AV-03, AV-10 (envío real) |
| URL y clave del gateway LLM (si no están en EasyPanel) | AV-06 |
| OK para contratar tránsito real (HERE/TomTom) | FV-05 punto opcional |
