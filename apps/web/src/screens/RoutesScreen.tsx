import { useState } from "react";
import { Route as RouteIcon, Link as LinkIcon, Send } from "lucide-react";
import { supabase } from "../lib/supabase";
import { canTasks, errText, useMe } from "../lib/me";
import { PageHead } from "../components/ui";
import { useRefs } from "../components/Crud";

type Stop = { visit_id: string; client: string | null; scheduled_at: string; eta: string; lat: number; lon: number };
type Plan = { order: Stop[]; km: number; minutes: number; polyline?: string; sin_ubicacion: string[] };
const hhmm = (s: string) => new Date(s).toLocaleTimeString("es-AR", { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const today = () => new Date().toLocaleDateString("sv-SE", { timeZone: "America/Argentina/Buenos_Aires" });

/** AV-02 — Ruteo de visitas del día: orden óptimo, horarios estimados y publicación a la app. */
export default function RoutesScreen() {
  const me = useMe();
  const refs = useRefs(["asset"]);
  const [asset, setAsset] = useState("");
  const [day, setDay] = useState(today());
  const [plan, setPlan] = useState<Plan | null>(null);
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);

  async function optimize() {
    setBusy(true); setErr(null); setMsg(null);
    const { data, error } = await supabase.functions.invoke("route-optimize", { body: { asset_id: asset, day } });
    setBusy(false);
    if (error) return setErr(error.message);
    setPlan(data as Plan);
  }
  function move(i: number, d: -1 | 1) {
    if (!plan) return;
    const o = [...plan.order]; const j = i + d;
    if (j < 0 || j >= o.length) return;
    [o[i], o[j]] = [o[j], o[i]];
    setPlan({ ...plan, order: o });
    setMsg("Orden cambiado a mano: los horarios estimados se recalculan al volver a optimizar.");
  }
  async function save(publish: boolean) {
    if (!plan) return;
    const { error } = await supabase.rpc("route_plan_save", { p_asset: asset, p_day: day, p_visits: plan.order.map((s) => s.visit_id),
      p_etas: plan.order.map((s) => s.eta), p_km: plan.km, p_minutes: plan.minutes, p_polyline: plan.polyline ?? "", p_publish: publish });
    if (error) return setErr(errText(error));
    setMsg(publish ? "Ruta publicada: el técnico ya la ve ordenada en la app." : "Ruta guardada como borrador.");
  }
  async function shareLink(s: Stop) {
    const { data, error } = await supabase.rpc("visit_share_create", { p_visit: s.visit_id });
    if (error) return setErr(errText(error));
    const url = `${location.origin}${location.pathname}#/s/${data}`;
    await navigator.clipboard.writeText(url);
    setMsg(`Link de seguimiento de ${s.client ?? "la visita"} copiado: ${url}`);
  }

  return (
    <div className="page narrow">
      <PageHead title="Ruteo de visitas" sub="Elegí a la persona y el día: el sistema ordena sus visitas para recorrer menos kilómetros, estima la hora de llegada a cada cliente y, al publicar, se la manda ordenada a la app." />
      {err && <div className="inline-err" role="alert">{err}</div>}
      {msg && <div className="card" role="status">{msg}</div>}
      <div className="toolbar">
        <label className="field">Persona
          <select value={asset} onChange={(e) => { setAsset(e.target.value); setPlan(null); }}>
            <option value="">Elegí…</option>{[...refs.asset].map(([id, n]) => <option key={id} value={id}>{n}</option>)}
          </select></label>
        <label className="field">Día<input type="date" value={day} onChange={(e) => { setDay(e.target.value); setPlan(null); }} /></label>
        <button className="btn primary" disabled={!asset || busy || !canTasks(me.role)} onClick={optimize}><RouteIcon size={15} /> {busy ? "Calculando…" : "Calcular ruta"}</button>
      </div>
      {plan && (
        <section className="card">
          <h2>{plan.order.length} visitas · {plan.km} km · {Math.floor(plan.minutes / 60)} h {plan.minutes % 60} min (incluye 20 min por visita)</h2>
          {plan.sin_ubicacion.length > 0 && <p className="inline-err">Sin ubicación (asignales un punto de control al cliente): {plan.sin_ubicacion.join(", ")}</p>}
          <ol style={{ display: "grid", gap: 6, paddingLeft: 20 }}>
            {plan.order.map((s, i) => (
              <li key={s.visit_id} className="toolbar" style={{ justifyContent: "space-between" }}>
                <span><b>{s.client ?? "Cliente"}</b> <span className="hint">· llega ~{hhmm(s.eta)} · agendada {hhmm(s.scheduled_at)}</span></span>
                <span>
                  <button className="btn sm ghost" aria-label="Subir" onClick={() => move(i, -1)}>↑</button>
                  <button className="btn sm ghost" aria-label="Bajar" onClick={() => move(i, 1)}>↓</button>
                  <button className="btn sm" onClick={() => shareLink(s)}><LinkIcon size={14} /> Link para el cliente</button>
                </span>
              </li>))}
          </ol>
          {plan.order.length > 0 && <div className="toolbar" style={{ marginTop: 12 }}>
            <button className="btn" onClick={() => save(false)}>Guardar borrador</button>
            <button className="btn primary" onClick={() => save(true)}><Send size={14} /> Publicar a la app</button>
          </div>}
        </section>
      )}
    </div>
  );
}
