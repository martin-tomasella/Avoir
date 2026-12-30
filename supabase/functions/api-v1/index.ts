// api-v1 — API pública para integraciones de clientes (NC-02 / AV-08). Lectura + POST /v1/tasks (alta por external_ref) y /v1/notifications (avisos de otros productos).
// Autenticación: Authorization: Bearer av_live_… (clave creada en Integraciones). La empresa sale de la clave.
// Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (las inyecta Supabase).
import { createClient } from "jsr:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const json = (body: unknown, status = 200, extra: Record<string, string> = {}) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", ...extra } });
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const TASK_STATUS = ["pending", "assigned", "in_progress", "done", "cancelled"];

async function sha256(s: string) {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
function since(v: string | null) {
  const t = v ? Date.parse(v) : Date.now() - 864e5;
  return Number.isNaN(t) ? null : new Date(t).toISOString();
}

const OPENAPI = {
  openapi: "3.0.3",
  info: { title: "Avoir API", version: "1.0.0", description: "Lectura de activos, posiciones, visitas, tareas, alarmas y formularios. Límite: 60 pedidos por minuto por clave." },
  components: { securitySchemes: { bearer: { type: "http", scheme: "bearer" } } },
  security: [{ bearer: [] }],
  paths: {
    "/v1/assets": { get: { summary: "Personas y activos" } },
    "/v1/positions/last": { get: { summary: "Última posición de cada activo (con atributos del equipo)" } },
    "/v1/positions": { get: { summary: "Historial de un activo (máx. 7 días, 5000 puntos)", parameters: [
      { name: "asset", in: "query", required: true, schema: { type: "string", format: "uuid" } },
      { name: "from", in: "query", schema: { type: "string", format: "date-time" } }, { name: "to", in: "query", schema: { type: "string", format: "date-time" } }] } },
    "/v1/events": { get: { summary: "Eventos de los equipos desde una fecha (default 24 h, máx. 1000)", parameters: [{ name: "since", in: "query", schema: { type: "string", format: "date-time" } }] } },
    "/v1/visits": { get: { summary: "Visitas de un día", parameters: [{ name: "day", in: "query", schema: { type: "string", format: "date" } }] } },
    "/v1/tasks": { get: { summary: "Tareas (últimas 500)", parameters: [{ name: "status", in: "query", schema: { type: "string", enum: TASK_STATUS } }] },
      post: { summary: "Crea o cambia una tarea por external_ref (asignar, reasignar, cancelar con cancel=true)",
        requestBody: { content: { "application/json": { schema: { type: "object", required: ["external_ref"], properties: {
          external_ref: { type: "string" }, title: { type: "string" }, description: { type: "string" },
          priority: { type: "string", enum: ["low", "normal", "high", "critical"] }, asset_id: { type: "string", format: "uuid" },
          client_id: { type: "string", format: "uuid" }, scheduled_at: { type: "string", format: "date-time" }, cancel: { type: "boolean" } } } } } } } },
    "/v1/notifications": { post: { summary: "Manda un aviso por WhatsApp o email a los contactos de la empresa. La clave tiene que tener permiso de avisos",
      description: "Mismo producto + clave en menos de 10 minutos no se repite, salvo severidad 3. Máximo 200 por hora. Responde cuántos contactos lo reciben según su severidad, tipo y horario.",
      requestBody: { content: { "application/json": { schema: { type: "object", required: ["producto", "titulo", "clave"], properties: {
        producto: { type: "string", example: "theron" }, tipo: { type: "string", enum: ["alarma", "normalizacion", "llegada", "vencimiento", "panico", "reporte"], default: "alarma" },
        severidad: { type: "integer", enum: [1, 2, 3], default: 2 }, titulo: { type: "string", maxLength: 200 }, detalle: { type: "string", maxLength: 1000 },
        clave: { type: "string", description: "Qué cosa avisa, p. ej. el id del sensor" }, url: { type: "string", format: "uri" }, ocurrido_at: { type: "string", format: "date-time" } } } } } } } },
    "/v1/alarms": { get: { summary: "Alarmas desde una fecha (default 24 h)", parameters: [{ name: "since", in: "query", schema: { type: "string", format: "date-time" } }] } },
    "/v1/form-submissions": { get: { summary: "Formularios enviados desde una fecha (default 24 h)", parameters: [{ name: "since", in: "query", schema: { type: "string", format: "date-time" } }] } },
  },
  "x-webhooks": {
    events: ["alarm.created", "alarm.closed", "visit.completed", "task.assigned", "task.started", "task.paused", "task.completed", "task.cancelled", "form.submitted", "workday.started", "workday.ended"],
    signature: "X-Signature: sha256=<hex HMAC-SHA256 del cuerpo con el secreto de la suscripción>",
  },
};

Deno.serve(async (req) => {
  const url = new URL(req.url);
  const path = url.pathname.replace(/^.*\/api-v1/, "") || "/";
  const write = req.method === "POST" && (path === "/v1/tasks" || path === "/v1/notifications");
  if (req.method !== "GET" && !write) return json({ error: "method_not_allowed" }, 405);
  if (path === "/v1/openapi.json") return json(OPENAPI);

  const key = req.headers.get("authorization")?.match(/^Bearer\s+(av_live_[0-9a-f]{48})$/)?.[1];
  if (!key) return json({ error: "unauthorized", message: "Falta Authorization: Bearer av_live_…" }, 401);
  const auth = await db.rpc("api_auth", { p_key_hash: await sha256(key) });
  if (auth.error) return json({ error: "internal" }, 500);
  if (!auth.data) return json({ error: "unauthorized", message: "Clave inválida o revocada" }, 401);
  const { company_id: c, allowed, can_notify, retry_after } = auth.data as { company_id: string; allowed: boolean; can_notify: boolean; retry_after: number };
  if (!allowed) return json({ error: "rate_limited" }, 429, { "Retry-After": String(retry_after) });

  if (write) {
    const avisos = path === "/v1/notifications";
    if (avisos && !can_notify) return json({ error: "forbidden", message: "La clave no tiene permiso para enviar avisos" }, 403);
    const body = await req.json().catch(() => null);
    if (!body || typeof body !== "object" || Array.isArray(body)) return json({ error: "bad_request", message: "Cuerpo JSON requerido" }, 400);
    const w = await db.rpc(avisos ? "api_notify" : "api_task_upsert", { p_company: c, p: body });
    if (w.error?.code === "54000") return json({ error: "rate_limited", message: w.error.message }, 429, { "Retry-After": "600" });
    if (w.error) return ["22023", "22P02", "22007", "22008"].includes(w.error.code)
      ? json({ error: "bad_request", message: w.error.message }, 400) : json({ error: "internal" }, 500);
    return json({ data: w.data });
  }

  const q = url.searchParams;
  let r;
  switch (path) {
    case "/v1/assets": r = await db.rpc("api_assets", { p_company: c }); break;
    case "/v1/positions/last": r = await db.rpc("api_positions_last", { p_company: c }); break;
    case "/v1/positions": {
      const asset = q.get("asset") ?? "";
      const to = q.get("to") ? since(q.get("to")) : new Date().toISOString();
      const from = since(q.get("from"));
      if (!/^[0-9a-f-]{36}$/i.test(asset) || !from || !to) return json({ error: "bad_request", message: "asset=uuid, from/to ISO 8601" }, 400);
      r = await db.rpc("api_positions_history", { p_company: c, p_asset: asset, p_from: from, p_to: to }); break;
    }
    case "/v1/events": {
      const s = since(q.get("since"));
      if (!s) return json({ error: "bad_request", message: "since=fecha ISO 8601" }, 400);
      r = await db.rpc("api_events", { p_company: c, p_since: s }); break;
    }
    case "/v1/visits": {
      const day = q.get("day") ?? new Date().toISOString().slice(0, 10);
      if (!DAY.test(day)) return json({ error: "bad_request", message: "day=AAAA-MM-DD" }, 400);
      r = await db.rpc("api_visits", { p_company: c, p_day: day }); break;
    }
    case "/v1/tasks": {
      const st = q.get("status");
      if (st && !TASK_STATUS.includes(st)) return json({ error: "bad_request", message: `status: ${TASK_STATUS.join(", ")}` }, 400);
      r = await db.rpc("api_tasks", { p_company: c, p_status: st }); break;
    }
    case "/v1/alarms":
    case "/v1/form-submissions": {
      const s = since(q.get("since"));
      if (!s) return json({ error: "bad_request", message: "since=fecha ISO 8601" }, 400);
      r = await db.rpc(path === "/v1/alarms" ? "api_alarms" : "api_form_submissions", { p_company: c, p_since: s }); break;
    }
    default: return json({ error: "not_found", docs: "/v1/openapi.json" }, 404);
  }
  if (r.error) return json({ error: "internal" }, 500);
  return json({ data: r.data });
});
