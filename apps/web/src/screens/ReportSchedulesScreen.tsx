import { useEffect, useState, type FormEvent } from "react";
import { CalendarClock, Download, Play } from "lucide-react";
import { supabase } from "../lib/supabase";
import { canConfig, errText, useMe } from "../lib/me";
import { PageHead } from "../components/ui";
import { db, fmtDateTime, useRefs } from "../components/Crud";

type Sched = { id: string; name: string; kind: string; frequency: string; hour: number; weekday: number; monthday: number; recipients: string[]; active: boolean; last_run_at: string | null; asset_id: string | null; group_id: string | null };
type Run = { id: string; schedule_id: string | null; kind: string; period_from: string; period_to: string; rows: number | null; file_path: string | null; file_pdf: string | null; file_xlsx: string | null; status: string; error: string | null; created_at: string };
const KIND: [string, string][] = [["visits", "Visitas"], ["tasks", "Tareas"], ["alarms", "Alarmas"], ["forms", "Formularios"], ["patrols", "Rondas"], ["workday", "Jornadas"], ["km", "Kilómetros"]];
const FREQ: [string, string][] = [["daily", "Diario"], ["weekly", "Semanal"], ["monthly", "Mensual"]];
const DAYS = ["", "lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo"];
const STATUS: Record<string, string> = { pending: "Generando", generated: "Listo para descargar", sent: "Listo · el envío figura en Avisos", error: "Error" };
const label = (l: [string, string][], k: string) => l.find(([x]) => x === k)?.[1] ?? k;

/** AV-07 — Reportes que se generan y mandan solos. */
export default function ReportSchedulesScreen() {
  const me = useMe();
  const edit = canConfig(me.role);
  const [list, setList] = useState<Sched[]>([]);
  const [runs, setRuns] = useState<Run[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [f, setF] = useState({ name: "", kind: "alarms", frequency: "weekly", hour: 8, weekday: 1, monthday: 1, recipients: "", who: "" });

  function load() {
    db.from("report_schedule").select("*").order("name").then(({ data }: { data: Sched[] | null }) => setList(data ?? []));
    db.from("report_run").select("*").order("created_at", { ascending: false }).limit(30).then(({ data }: { data: Run[] | null }) => setRuns(data ?? []));
  }
  useEffect(load, []);
  const refs = useRefs(["asset", "group"]);

  async function create(e: FormEvent) {
    e.preventDefault();
    const recipients = f.recipients.split(/[\s,;]+/).filter(Boolean);
    if (!recipients.length || recipients.some((r) => !/^([^\s@]+@[^\s@]+\.[^\s@]+|\+[1-9]\d{7,14})$/.test(r))) return setErr("Revisá los destinatarios: emails o WhatsApp con código de país (+549…), separados por coma.");
    const { who, ...rest } = f;
    const { error } = await db.from("report_schedule").insert({ ...rest, recipients, company_id: me.company_id,
      asset_id: who.startsWith("a:") ? who.slice(2) : null, group_id: who.startsWith("g:") ? who.slice(2) : null });
    if (error) return setErr(errText(error));
    setF({ ...f, name: "", recipients: "" }); setErr(null); load();
  }
  async function toggle(s: Sched) {
    const { error } = await db.from("report_schedule").update({ active: !s.active }).eq("id", s.id);
    if (error) setErr(errText(error)); else load();
  }
  async function runNow(s: Sched) {
    const { error } = await supabase.rpc("report_run_now", { p_schedule: s.id });
    if (error) return setErr(errText(error));
    setErr(null); setTimeout(load, 5000);
  }
  async function download(path: string) {
    const { data, error } = await supabase.storage.from("reports").createSignedUrl(path, 300, { download: true });
    if (error) return setErr(error.message);
    location.href = data.signedUrl;
  }
  const only = (s: Sched) => refs.asset.get(s.asset_id ?? "") ?? refs.group.get(s.group_id ?? "");
  const when = (s: Sched) => `${label(FREQ, s.frequency)}${s.frequency === "weekly" ? ` (${DAYS[s.weekday]})` : s.frequency === "monthly" ? ` (día ${s.monthday})` : ""} a las ${String(s.hour).padStart(2, "0")}:00`;

  return (
    <div className="page narrow">
      <PageHead title="Reportes programados" sub="Elegí qué reporte, cada cuánto y a quién. Se genera solo en PDF y Excel, y llega por email o WhatsApp con un link de descarga válido por 7 días." />
      {err && <div className="inline-err" role="alert">{err}</div>}
      <section className="card">
        <h2>Programados</h2>
        {list.length ? list.map((s) => (
          <div key={s.id} className="toolbar" style={{ borderBottom: "1px solid var(--line)", padding: "8px 0" }}>
            <div style={{ flex: 1 }}><b>{s.name}</b> · {label(KIND, s.kind)}{only(s) && ` · ${only(s)}`}{!s.active && <span className="hint"> · pausado</span>}
              <div className="hint">{when(s)} → {s.recipients.join(", ")} · último: {fmtDateTime(s.last_run_at)}</div></div>
            {edit && <button className="btn sm" onClick={() => runNow(s)}><Play size={14} /> Enviar ahora</button>}
            {edit && <button className="btn sm ghost" onClick={() => toggle(s)}>{s.active ? "Pausar" : "Activar"}</button>}
          </div>)) : <p className="hint">Todavía no hay reportes programados.</p>}
      </section>
      {edit && (
        <section className="card">
          <h2>Nuevo reporte programado</h2>
          <form onSubmit={create} style={{ display: "grid", gap: 10 }}>
            <div className="toolbar">
              <label className="field">Nombre<input value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="Alarmas de la semana" required /></label>
              <label className="field">Reporte<select value={f.kind} onChange={(e) => setF({ ...f, kind: e.target.value })}>{KIND.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
              <label className="field">De quién<select value={f.who} onChange={(e) => setF({ ...f, who: e.target.value })}>
                <option value="">Toda la empresa</option>
                {refs.group.size > 0 && <optgroup label="Grupo">{[...refs.group].map(([id, n]) => <option key={id} value={`g:${id}`}>{n}</option>)}</optgroup>}
                <optgroup label="Persona">{[...refs.asset].map(([id, n]) => <option key={id} value={`a:${id}`}>{n}</option>)}</optgroup></select></label>
              <label className="field">Frecuencia<select value={f.frequency} onChange={(e) => setF({ ...f, frequency: e.target.value })}>{FREQ.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
              {f.frequency === "weekly" && <label className="field">Día<select value={f.weekday} onChange={(e) => setF({ ...f, weekday: +e.target.value })}>{DAYS.slice(1).map((d, i) => <option key={d} value={i + 1}>{d}</option>)}</select></label>}
              {f.frequency === "monthly" && <label className="field">Día del mes<input type="number" min={1} max={28} value={f.monthday} onChange={(e) => setF({ ...f, monthday: +e.target.value })} /></label>}
              <label className="field">Hora<input type="number" min={0} max={23} value={f.hour} onChange={(e) => setF({ ...f, hour: +e.target.value })} /></label>
            </div>
            <label className="field">Destinatarios (emails o WhatsApp, separados por coma)<input value={f.recipients} onChange={(e) => setF({ ...f, recipients: e.target.value })} placeholder="gerencia@cliente.com, +5491122334455" required /></label>
            <div><button className="btn primary" type="submit"><CalendarClock size={14} /> Programar</button></div>
          </form>
        </section>
      )}
      <section className="card">
        <h2>Últimos generados</h2>
        {runs.length ? (
          <div className="tbl-wrap"><table className="tbl">
            <thead><tr><th>Reporte</th><th>Período</th><th className="r">Filas</th><th>Estado</th><th /></tr></thead>
            <tbody>{runs.map((r) => (
              <tr key={r.id}><td>{list.find((s) => s.id === r.schedule_id)?.name ?? label(KIND, r.kind)}</td>
                <td>{fmtDateTime(r.period_from)} a {fmtDateTime(r.period_to)}</td><td className="r">{r.rows ?? "—"}</td>
                <td title={r.error ?? ""}>{STATUS[r.status] ?? r.status}{r.error && r.status !== "error" ? " (sin email)" : ""}</td>
                <td className="r">{([["PDF", r.file_pdf], ["Excel", r.file_xlsx], ["CSV", r.file_path]] as const).map(([l, p]) => p && <button key={l} className="btn sm" onClick={() => download(p)}><Download size={14} /> {l}</button>)}</td></tr>))}
            </tbody></table></div>
        ) : <p className="hint">Nada generado todavía.</p>}
      </section>
    </div>
  );
}
