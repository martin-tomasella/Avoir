// route-optimize — orden y horarios de las visitas del día para una o varias personas (NC-04 / AV-02). No guarda nada.
// Pedido: { day, asset_id } · { day, asset_ids, unassigned: true } reparte también las visitas sin asignar ·
//         { day, asset_id, order: [visit_id…] } respeta ese orden y solo recalcula horarios.
// Env: SUPABASE_URL, SUPABASE_ANON_KEY, OSRM_URL (default: servidor público de OSRM; el propio está en infra/osrm).
import { createClient } from "jsr:@supabase/supabase-js@2";
import { schedule, solve, type Stop, type Tech } from "./solver.ts";

const OSRM = (Deno.env.get("OSRM_URL") || "https://router.project-osrm.org").replace(/\/$/, "");
const ALLOWED = ["https://avoir-seven.vercel.app", "https://auxiliares007-avoir-web.z8ixjp.easypanel.host", "http://localhost:5173"];
const TZ = "-03:00"; // ponytail: hora argentina fija; usar company.timezone cuando haya empresas de otro huso
const MAX = 90; // el OSRM público acepta hasta 100 puntos por matriz

type Row = { visit_id: string; asset_id: string | null; client: string | null; scheduled_at: string; window_from: string | null;
  window_to: string | null; service_min: number; lat: number | null; lon: number | null };
type Pt = { lat: number; lon: number };

async function osrm(path: string) {
  const r = await fetch(`${OSRM}/${path}`, { signal: AbortSignal.timeout(15_000) });
  const j = await r.json().catch(() => null);
  if (!r.ok || j?.code !== "Ok") throw new Error(`El servicio de ruteo no respondió (${j?.message ?? r.status}).`);
  return j;
}
const coords = (ps: Pt[]) => ps.map((p) => `${p.lon},${p.lat}`).join(";");

Deno.serve(async (req) => {
  const origin = req.headers.get("origin");
  const h: Record<string, string> = { "Vary": "Origin", "Content-Type": "application/json" };
  if (origin && ALLOWED.includes(origin)) {
    h["Access-Control-Allow-Origin"] = origin;
    h["Access-Control-Allow-Headers"] = "authorization, x-client-info, apikey, content-type";
  }
  if (req.method === "OPTIONS") return new Response(null, { headers: h });
  const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: h });

  const b = await req.json().catch(() => ({}));
  const assets: string[] = Array.isArray(b.asset_ids) ? [...new Set<string>(b.asset_ids)] : b.asset_id ? [b.asset_id] : [];
  if (!assets.length || assets.length > 20 || !/^\d{4}-\d{2}-\d{2}$/.test(b.day ?? "")) return json({ error: "Elegí al menos una persona y el día." }, 400);

  // Con la sesión del usuario: la base decide qué puede ver.
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } }, auth: { persistSession: false } });
  const { data, error } = await db.rpc("route_stops", { p_day: b.day, p_assets: assets, p_unassigned: !!b.unassigned });
  if (error) return json({ error: error.code === "42501" ? "No tenés permiso para planificar rutas." : error.message }, 403);
  const all = data as Row[];
  let rows = all.filter((r) => r.lat != null && r.lon != null);
  const sin_ubicacion = all.filter((r) => r.lat == null || r.lon == null).map((r) => r.client ?? r.visit_id);
  if (rows.length > MAX) return json({ error: `Son ${rows.length} visitas; el máximo por cálculo es ${MAX}. Elegí menos personas.` }, 400);
  if (Array.isArray(b.order)) rows = (b.order as string[]).flatMap((id) => rows.find((r) => r.visit_id === id) ?? []);

  // Hoy se parte de donde está cada uno (si reportó en las últimas 12 h); otro día, de la primera visita.
  const at = (hhmm: string) => Date.parse(`${b.day}T${hhmm}:00${TZ}`) / 1000;
  const today = new Date().toLocaleDateString("sv-SE", { timeZone: "America/Argentina/Buenos_Aires" }) === b.day;
  const ready = Math.max(at("08:00"), today ? Date.now() / 1000 : 0);
  const { data: live } = today ? await db.from("asset_live").select("asset_id,lat,lon,ts").in("asset_id", assets) : { data: [] };
  const pts: Pt[] = rows.map((r) => ({ lat: r.lat!, lon: r.lon! }));
  const techs: Tech[] = assets.map((id) => {
    const l = (live ?? []).find((x) => x.asset_id === id);
    if (!l?.lat || Date.now() - Date.parse(l.ts) > 12 * 36e5) return { ready };
    pts.push({ lat: l.lat, lon: l.lon });
    return { ready, start: pts.length - 1 };
  });
  const stops: Stop[] = rows.map((r, node) => ({ node, service: r.service_min * 60,
    from: r.window_from ? at(r.window_from) : undefined, to: r.window_to ? at(r.window_to) : undefined }));

  try {
    const m = pts.length > 1 ? await osrm(`table/v1/driving/${coords(pts)}?annotations=duration,distance`) : { durations: [[0]], distances: [[0]] };
    const time = (m.durations as (number | null)[][]).map((r) => r.map((x) => x ?? 864e2)); // sin camino posible: un día
    const plan = Array.isArray(b.order) ? [rows.map((_, i) => i)] : solve(stops, techs, time);
    const routes = await Promise.all(plan.map(async (r, k) => {
      const s = schedule(r, techs[k], stops, time);
      const path = [...(techs[k].start != null ? [techs[k].start!] : []), ...r.map((i) => stops[i].node)];
      const km = path.slice(1).reduce((a, n, i) => a + (m.distances[path[i]][n] ?? 0), 0) / 1000;
      // El dibujo es accesorio: si falla, la ruta sirve igual.
      const line = path.length > 1 ? await osrm(`route/v1/driving/${coords(path.map((n) => pts[n]))}?overview=simplified&geometries=geojson`).catch(() => null) : null;
      return {
        asset_id: assets[k], km: Math.round(km * 10) / 10, minutes: r.length ? Math.round((s.end - techs[k].ready) / 60) : 0,
        polyline: line ? JSON.stringify(line.routes[0].geometry) : null,
        order: s.visits.map((v) => ({ ...rows[v.stop], eta: new Date(v.eta * 1000).toISOString(), late_min: Math.ceil(v.late / 60) })),
      };
    }));
    return json({ ...routes[0], routes, sin_ubicacion }); // los campos sueltos son los que lee la web anterior
  } catch (e) {
    return json({ error: (e as Error).message }, 502);
  }
});
