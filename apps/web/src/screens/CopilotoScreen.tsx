import { useState, type FormEvent } from "react";
import { Sparkles, Send } from "lucide-react";
import { supabase } from "../lib/supabase";
import { canTasks, useMe } from "../lib/me";
import { ALARM_LABEL } from "../lib/data";
import { Empty, PageHead } from "../components/ui";

type Datos = {
  activos: { nombre: string; km: number; vel_max_kmh: number | null; ultimo_reporte: string | null; saltos_gps_descartados: number }[];
  visitas: { planificadas: number; realizadas: number };
  tareas: { total: number; terminadas: number };
  alarmas: { total: number; sin_cerrar: number; por_tipo: Record<string, number> };
  jornadas: unknown[]; formularios: number;
};
type Res = { respuesta: string | null; aviso?: string; periodo: string; datos: Datos };
const EJEMPLOS = ["¿Quién recorrió más km esta semana?", "¿Qué visitas quedaron sin cerrar ayer?", "¿Qué alarmas siguen abiertas?", "¿Cómo viene el día hoy?"];

/** AV-06 — Preguntas en español sobre la operación, con los datos usados a la vista. */
export default function CopilotoScreen() {
  const me = useMe();
  const [q, setQ] = useState("");
  const [dias, setDias] = useState(7);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [res, setRes] = useState<(Res & { pregunta: string }) | null>(null);

  if (me.role && !canTasks(me.role)) return <div className="page narrow"><Empty icon={Sparkles} title="Solo supervisión">El copiloto muestra datos de toda la empresa.</Empty></div>;

  async function ask(pregunta: string) {
    if (!pregunta.trim() || busy) return;
    setBusy(true); setErr(null); setQ(pregunta);
    const { data, error } = await supabase.functions.invoke("flota-copiloto", { body: { pregunta, dias } });
    setBusy(false);
    if (error) {
      const b = await (error as { context?: Response }).context?.json?.().catch(() => null);
      return setErr(b?.error ?? "No se pudo consultar. Probá de nuevo en un momento.");
    }
    setRes({ ...(data as Res), pregunta });
  }
  const d = res?.datos;
  const descartados = d?.activos.reduce((s, a) => s + a.saltos_gps_descartados, 0) ?? 0;

  return (
    <div className="page narrow">
      <PageHead title="Copiloto" sub="Preguntá en español sobre recorridos, visitas, tareas, jornadas y alarmas. Responde con los datos de tu empresa, que quedan abajo para que los verifiques." />
      <form className="card" onSubmit={(e: FormEvent) => { e.preventDefault(); ask(q); }}>
        <div className="toolbar">
          <label className="field" style={{ flex: 1, minWidth: 220 }}>Tu pregunta
            <input value={q} onChange={(e) => setQ(e.target.value)} maxLength={500} placeholder={EJEMPLOS[0]} /></label>
          <label className="field">Período, si no lo nombrás
            <select value={dias} onChange={(e) => setDias(+e.target.value)}><option value={1}>Hoy</option><option value={7}>7 días</option><option value={30}>30 días</option></select></label>
          <button className="btn primary" disabled={busy || !q.trim()}><Send size={15} /> {busy ? "Consultando…" : "Preguntar"}</button>
        </div>
        <div className="toolbar" style={{ marginTop: 10 }}>{EJEMPLOS.map((e) => <button key={e} type="button" className="btn sm ghost" disabled={busy} onClick={() => ask(e)}>{e}</button>)}</div>
      </form>
      {err && <div className="inline-err" role="alert">{err}</div>}
      {res && d && (
        <section className="card" aria-live="polite" aria-busy={busy}>
          <h2>{res.pregunta}</h2>
          <p style={{ whiteSpace: "pre-wrap" }} className={res.respuesta ? undefined : "muted"}>{res.respuesta ?? res.aviso}</p>
          <h3 style={{ marginTop: 16 }}>Datos: {res.periodo}</h3>
          <p className="hint">
            Visitas {d.visitas.realizadas} de {d.visitas.planificadas} · Tareas terminadas {d.tareas.terminadas} de {d.tareas.total} · Jornadas {d.jornadas.length} · Formularios {d.formularios} ·
            Alarmas {d.alarmas.total} ({d.alarmas.sin_cerrar} sin cerrar){Object.entries(d.alarmas.por_tipo).map(([t, n]) => ` · ${ALARM_LABEL[t] ?? t}: ${n}`).join("")}
          </p>
          <div className="tbl-wrap"><table className="tbl">
            <thead><tr><th>Persona</th><th className="r">Km</th><th className="r">Vel. máx.</th><th>Último reporte</th></tr></thead>
            <tbody>{d.activos.map((a, i) => (
              <tr key={i}><td>{a.nombre}</td><td className="num r">{a.km.toLocaleString("es-AR")}</td>
                <td className="num r">{a.vel_max_kmh == null ? "—" : `${Math.round(a.vel_max_kmh)} km/h`}</td><td className="num">{a.ultimo_reporte ?? "Sin datos"}</td></tr>))}
            </tbody></table></div>
          {descartados > 0 && <p className="hint">Se descartaron {descartados} posiciones con saltos de GPS imposibles.</p>}
        </section>
      )}
    </div>
  );
}
