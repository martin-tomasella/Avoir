import { useEffect, useRef, useState } from "react";
import maplibregl from "maplibre-gl";
import { Route as RouteIcon, Link as LinkIcon, Send, ChevronUp, ChevronDown, GripVertical } from "lucide-react";
import { supabase } from "../lib/supabase";
import { canTasks, errText, useMe } from "../lib/me";
import { fitTo, setGeo, useMapView } from "../lib/map";
import { PageHead } from "../components/ui";
import { useRefs } from "../components/Crud";

type Stop = { visit_id: string; client: string | null; scheduled_at: string; window_from: string | null; window_to: string | null; eta: string; late_min: number; lat: number; lon: number };
type Route = { asset_id: string; order: Stop[]; km: number; minutes: number; polyline: string | null };
type Plan = { routes: Route[]; sin_ubicacion: string[] };
const hhmm = (s: string) => new Date(s).toLocaleTimeString("es-AR", { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const today = () => new Date().toLocaleDateString("sv-SE", { timeZone: "America/Argentina/Buenos_Aires" });
const COLORS = ["#e86bd8", "#3da9fc", "#edb43f", "#3dd68c", "#a78bfa", "#ff8a5b", "#4dd0c8", "#c0ca5a"];
const win = (s: Stop) => s.window_from || s.window_to ? `${s.window_from ? `desde ${s.window_from}` : ""}${s.window_from && s.window_to ? " " : ""}${s.window_to ? `hasta ${s.window_to}` : ""}` : null;

/** AV-02 — Planificación del día: orden óptimo por persona, reparto entre varias, ajuste a mano y publicación a la app. */
export default function RoutesScreen() {
  const me = useMe();
  const refs = useRefs(["asset"]);
  const [who, setWho] = useState<string[]>([]);
  const [day, setDay] = useState(today());
  const [free, setFree] = useState(true);
  const [plan, setPlan] = useState<Plan | null>(null);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const drag = useRef<{ k: number; i: number } | null>(null);

  async function call(body: Record<string, unknown>): Promise<Plan | null> {
    setBusy(true); setErr(null); setMsg(null);
    const { data, error } = await supabase.functions.invoke("route-optimize", { body });
    setBusy(false);
    if (error) {
      const b = await (error as { context?: Response }).context?.json?.().catch(() => null);
      setErr(b?.error ?? "No se pudo calcular la ruta. Probá de nuevo en un momento.");
      return null;
    }
    return data as Plan;
  }
  const reset = () => { setPlan(null); setMsg(null); };
  async function optimize() { setPlan(await call({ day, asset_ids: who, unassigned: free })); }
  /** Cambia el orden a mano y recalcula los horarios con ese orden. */
  async function move(k: number, from: number, to: number) {
    if (!plan || busy || from === to || to < 0 || to >= plan.routes[k].order.length) return;
    const before = plan, o = [...plan.routes[k].order];
    o.splice(to, 0, ...o.splice(from, 1));
    const put = (r: Route) => setPlan({ ...before, routes: before.routes.map((x, j) => j === k ? r : x) });
    put({ ...before.routes[k], order: o });
    // La primera persona es la de la ruta; las demás van porque una visita repartida puede figurar todavía a su nombre.
    const id = before.routes[k].asset_id;
    const res = await call({ day, asset_ids: [id, ...who.filter((x) => x !== id)], order: o.map((s) => s.visit_id), unassigned: true });
    if (res?.routes[0].order.length === o.length) return put(res.routes[0]);
    setPlan(before);
    if (res) setErr("Alguna visita cambió mientras planificabas. Volvé a calcular.");
  }
  async function save(publish: boolean) {
    if (!plan) return;
    setBusy(true); setErr(null);
    const { data, error } = await supabase.rpc("routes_save" as never, { p_day: day, p_publish: publish, p_routes: plan.routes.map((r) => ({
      asset_id: r.asset_id, km: r.km, minutes: r.minutes, polyline: r.polyline, visits: r.order.map((s) => ({ id: s.visit_id, eta: s.eta })) })) } as never);
    setBusy(false);
    if (error) return setErr(errText(error));
    setMsg(publish ? `Publicado: ${data} visitas ya están ordenadas en la app de cada persona.` : "Guardado como borrador. La app todavía no lo muestra.");
  }
  async function shareLink(s: Stop) {
    const { data, error } = await supabase.rpc("visit_share_create", { p_visit: s.visit_id });
    if (error) return setErr(errText(error));
    const url = `${location.origin}${location.pathname}#/s/${data}`;
    await navigator.clipboard.writeText(url).catch(() => {});
    setMsg(`Link de seguimiento de ${s.client ?? "la visita"}: ${url}`);
  }

  const people = [...refs.asset].sort((a, b) => a[1].localeCompare(b[1]));
  const count = plan?.routes.reduce((n, r) => n + r.order.length, 0) ?? 0;
  const late = plan?.routes.flatMap((r) => r.order).filter((s) => s.late_min > 0).length ?? 0;
  return (
    <div className="page">
      <PageHead title="Planificación del día" sub="Elegí una o más personas: el sistema reparte y ordena las visitas para recorrer menos, respetando los horarios de cada cliente. Ajustá el orden arrastrando y publicalo en la app." />
      {err && <div className="inline-err" role="alert">{err}</div>}
      {msg && <div className="card" role="status" style={{ wordBreak: "break-word" }}>{msg}</div>}
      <section className="card">
        <fieldset style={{ border: 0, padding: 0, margin: 0 }}><legend className="hint">Personas</legend>
          <div className="toolbar">{people.map(([id, n]) => (
            <label key={id} className="chk"><input type="checkbox" checked={who.includes(id)} disabled={!who.includes(id) && who.length >= 20}
              onChange={(e) => { setWho(e.target.checked ? [...who, id] : who.filter((x) => x !== id)); reset(); }} /> {n}</label>))}
          </div></fieldset>
        <div className="toolbar" style={{ marginTop: 12 }}>
          <label className="field">Día<input type="date" value={day} onChange={(e) => { setDay(e.target.value); reset(); }} /></label>
          <label className="chk"><input type="checkbox" checked={free} onChange={(e) => { setFree(e.target.checked); reset(); }} /> Repartir también las visitas sin asignar</label>
          <button className="btn primary" disabled={!who.length || busy || !canTasks(me.role)} onClick={optimize}><RouteIcon size={15} /> {busy ? "Calculando…" : "Calcular"}</button>
        </div>
      </section>
      {plan && plan.sin_ubicacion.length > 0 && <p className="inline-err">Sin ubicación, quedaron afuera (asignale un punto de control al cliente): {plan.sin_ubicacion.join(", ")}</p>}
      {plan && !count && <p className="card muted">No hay visitas pendientes para ese día.</p>}
      {plan && count > 0 && (
        <>
          <div className="toolbar">
            <button className="btn primary" disabled={busy} onClick={() => save(true)}><Send size={14} /> Publicar a la app</button>
            <button className="btn" disabled={busy} onClick={() => save(false)}>Guardar borrador</button>
            <span className="hint">{count} visitas · {Math.round(plan.routes.reduce((a, r) => a + r.km, 0))} km en total{late > 0 && <b style={{ color: "var(--alarm)" }}> · {late} fuera del horario pedido</b>}</span>
          </div>
          <RouteMap routes={plan.routes} />
          <div style={{ display: "grid", gap: 16, gridTemplateColumns: "repeat(auto-fit, minmax(min(100%, 340px), 1fr))", alignItems: "start" }} aria-busy={busy}>
            {plan.routes.map((r, k) => (
              <section key={r.asset_id} className="card" aria-label={`Ruta de ${refs.asset.get(r.asset_id)}`}>
                <h2><span aria-hidden="true" style={{ display: "inline-block", width: 10, height: 10, borderRadius: 5, background: COLORS[k % COLORS.length], marginRight: 8 }} />{refs.asset.get(r.asset_id)}</h2>
                <p className="hint">{r.order.length} visitas · {r.km} km · {Math.floor(r.minutes / 60)} h {r.minutes % 60} min</p>
                <ol style={{ listStyle: "none", padding: 0, margin: 0, display: "grid", gap: 4 }}>
                  {r.order.map((s, i) => (
                    <li key={s.visit_id} draggable={!busy} style={{ display: "flex", gap: 8, alignItems: "center", padding: "6px 0", borderTop: "1px solid var(--line)", cursor: "grab" }}
                      onDragStart={() => { drag.current = { k, i }; }} onDragOver={(e) => { if (drag.current?.k === k) e.preventDefault(); }}
                      onDrop={(e) => { e.preventDefault(); const d = drag.current; drag.current = null; if (d?.k === k) move(k, d.i, i); }}>
                      <GripVertical size={14} aria-hidden="true" className="muted" />
                      <span className="num" style={{ width: 18 }}>{i + 1}</span>
                      <span style={{ flex: 1, minWidth: 0 }}><b>{s.client ?? "Cliente"}</b>
                        <span className="hint" style={{ display: "block" }}>llega ~<b className="num">{hhmm(s.eta)}</b>{win(s) ? ` · pidió ${win(s)}` : ""}
                          {s.late_min > 0 && <b style={{ color: "var(--alarm)" }}> · {s.late_min} min tarde</b>}</span></span>
                      <button className="icon-btn" aria-label={`Subir ${s.client ?? "visita"}`} disabled={busy || i === 0} onClick={() => move(k, i, i - 1)}><ChevronUp size={15} /></button>
                      <button className="icon-btn" aria-label={`Bajar ${s.client ?? "visita"}`} disabled={busy || i === r.order.length - 1} onClick={() => move(k, i, i + 1)}><ChevronDown size={15} /></button>
                      <button className="icon-btn" aria-label={`Copiar link de seguimiento de ${s.client ?? "la visita"}`} title="Copiar link para el cliente" onClick={() => shareLink(s)}><LinkIcon size={14} /></button>
                    </li>))}
                </ol>
              </section>))}
          </div>
        </>
      )}
    </div>
  );
}

function RouteMap({ routes }: { routes: Route[] }) {
  const { el, map, styled } = useMapView();
  useEffect(() => {
    if (!map || !styled) return;
    setGeo(map, "routes", { type: "FeatureCollection", features: routes.flatMap((r, k) => r.polyline
      ? [{ type: "Feature" as const, geometry: JSON.parse(r.polyline), properties: { color: COLORS[k % COLORS.length] } }] : []) },
      [{ id: "routes", type: "line", source: "routes", paint: { "line-color": ["get", "color"], "line-width": 4, "line-opacity": 0.8 } }]);
  }, [map, styled, routes]);
  useEffect(() => {
    if (!map) return;
    const marks = routes.flatMap((r, k) => r.order.map((s, i) => {
      const d = document.createElement("div");
      d.textContent = String(i + 1);
      d.title = s.client ?? "";
      d.style.cssText = `width:24px;height:24px;border-radius:12px;display:grid;place-items:center;font:600 12px var(--mono, monospace);color:#111;border:2px solid #fff;background:${COLORS[k % COLORS.length]}`;
      return new maplibregl.Marker({ element: d }).setLngLat([s.lon, s.lat]).addTo(map);
    }));
    fitTo(map, routes.flatMap((r) => r.order));
    return () => marks.forEach((m) => m.remove());
  }, [map, routes]);
  return <div ref={el} role="region" aria-label="Mapa de las rutas" style={{ height: 340, borderRadius: 14, overflow: "hidden", position: "relative" }} />;
}
