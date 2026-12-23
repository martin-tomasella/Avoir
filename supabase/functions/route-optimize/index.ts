// route-optimize — propone el orden de las visitas del día de una persona (AV-02).
// Usa OSRM /trip (problema del viajante) desde la posición actual del técnico. No guarda: la web confirma y llama
// a route_plan_save. Env: SUPABASE_URL, SUPABASE_ANON_KEY, OSRM_URL (default: servidor público de OSRM;
// cambiar al propio de EasyPanel cuando esté, NC-04).
import { createClient } from "jsr:@supabase/supabase-js@2";

const OSRM = Deno.env.get("OSRM_URL") ?? "https://router.project-osrm.org";
const SERVICE_MIN = 20; // minutos estimados en cada visita
const ALLOWED = ["https://avoir-seven.vercel.app", "https://auxiliares007-avoir-web.z8ixjp.easypanel.host", "http://localhost:5173"];

function cors(origin: string | null): Record<string, string> {
  return origin && ALLOWED.includes(origin)
    ? { "Access-Control-Allow-Origin": origin, "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
        "Access-Control-Allow-Methods": "POST, OPTIONS", "Vary": "Origin" }
    : { "Vary": "Origin" };
}
type Cand = { visit_id: string; client: string | null; scheduled_at: string; lat: number | null; lon: number | null };

Deno.serve(async (req) => {
  const h = cors(req.headers.get("origin"));
  if (req.method === "OPTIONS") return new Response(null, { headers: h });
  const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...h, "Content-Type": "application/json" } });

  const { asset_id, day } = await req.json().catch(() => ({}));
  if (!asset_id || !/^\d{4}-\d{2}-\d{2}$/.test(day ?? "")) return json({ error: "asset_id y day (AAAA-MM-DD) son obligatorios" }, 400);
  // Con el JWT del usuario: la RLS y los chequeos de las funciones deciden qué puede ver.
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } }, auth: { persistSession: false } });

  const { data: cands, error } = await db.rpc("route_candidates", { p_asset: asset_id, p_day: day });
  if (error) return json({ error: error.message }, 403);
  const all = cands as Cand[];
  const stops = all.filter((c) => c.lat != null && c.lon != null);
  const sinUbicacion = all.filter((c) => c.lat == null || c.lon == null).map((c) => c.client ?? c.visit_id);
  if (!stops.length) return json({ order: [], km: 0, minutes: 0, sin_ubicacion: sinUbicacion });

  const { data: live } = await db.from("asset_live").select("lat,lon").eq("asset_id", asset_id).maybeSingle();
  const start = live?.lat != null ? [{ lat: live.lat as number, lon: live.lon as number }] : [];
  const pts = [...start, ...stops];
  if (pts.length < 2) {
    return json({ order: stops.map((s) => ({ ...s, eta: s.scheduled_at })), km: 0, minutes: SERVICE_MIN, sin_ubicacion: sinUbicacion });
  }

  const coords = pts.map((p) => `${p.lon},${p.lat}`).join(";");
  const r = await fetch(`${OSRM}/trip/v1/driving/${coords}?roundtrip=false&source=first&geometries=geojson&overview=full`,
    { signal: AbortSignal.timeout(15_000) });
  const trip = await r.json().catch(() => null);
  if (!r.ok || trip?.code !== "Ok") return json({ error: `OSRM: ${trip?.message ?? r.status}` }, 502);

  // waypoints[i].waypoint_index = posición de la entrada i en el recorrido óptimo.
  const offset = start.length;
  const ordered = trip.waypoints.map((w: { waypoint_index: number }, i: number) => ({ i, pos: w.waypoint_index }))
    .filter((x: { i: number }) => x.i >= offset).sort((a: { pos: number }, b: { pos: number }) => a.pos - b.pos)
    .map((x: { i: number }) => stops[x.i - offset]);

  // ETA: desde ahora (o 08:00 si es otro día) sumando cada tramo + tiempo de servicio.
  const legs: { duration: number }[] = trip.trips[0].legs;
  const today = new Date().toLocaleDateString("sv-SE", { timeZone: "America/Argentina/Buenos_Aires" }) === day;
  let t = today ? Date.now() : Date.parse(`${day}T08:00:00-03:00`);
  const legOffset = offset ? 0 : -1; // sin punto de partida, la primera visita no tiene tramo previo
  const order = ordered.map((s: Cand, k: number) => {
    const leg = legs[k + legOffset];
    t += (leg ? leg.duration * 1000 : 0) + (k > 0 ? SERVICE_MIN * 60e3 : 0);
    return { ...s, eta: new Date(t).toISOString() };
  });
  return json({
    order, km: Math.round(trip.trips[0].distance / 10) / 100,
    minutes: Math.round(trip.trips[0].duration / 60 + SERVICE_MIN * order.length),
    polyline: JSON.stringify(trip.trips[0].geometry), sin_ubicacion: sinUbicacion,
  });
});
