// eta-refresh — recalcula la llegada de las visitas en camino con OSRM (NC-03). Cada 2 minutos por visita.
// La despiertan "voy para allá" y pg_cron. Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, OSRM_URL (opcional).
import { createClient } from "jsr:@supabase/supabase-js@2";

const OSRM = (Deno.env.get("OSRM_URL") || "https://router.project-osrm.org").replace(/\/$/, "");
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
type V = { id: string; lat: number | null; lon: number | null; to_lat: number | null; to_lon: number | null };

async function eta(v: V) {
  let seconds: number | null = null; // sin posición, sin destino o sin OSRM queda la hora planificada
  if (v.lat != null && v.to_lat != null) {
    try {
      const r = await fetch(`${OSRM}/route/v1/driving/${v.lon},${v.lat};${v.to_lon},${v.to_lat}?overview=false`, { signal: AbortSignal.timeout(8_000) });
      const j = await r.json();
      if (j.code === "Ok") seconds = Math.round(j.routes[0].duration);
    } catch (e) { console.error("OSRM", String(e)); }
  }
  const { error } = await db.rpc("eta_set", { p_visit: v.id, p_seconds: seconds });
  if (error) console.error("eta_set", v.id, error.message);
  return seconds != null;
}

Deno.serve(async () => {
  const { data, error } = await db.rpc("eta_take");
  if (error) return Response.json({ error: error.message }, { status: 500 });
  const res = await Promise.all((data as V[]).map(eta));
  return Response.json({ visitas: res.length, con_ruta: res.filter(Boolean).length });
});
