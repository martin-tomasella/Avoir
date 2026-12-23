import { useEffect, useState, type FormEvent } from "react";
import { Footprints, Printer, Tag as TagIcon } from "lucide-react";
import QRCode from "qrcode";
import { supabase } from "../lib/supabase";
import { canConfig, errText, useMe } from "../lib/me";
import { Empty, PageHead } from "../components/ui";
import { db, fmtDateTime, useRefs } from "../components/Crud";

type Patrol = { id: string; name: string; points: string[]; frequency_min: number; tolerance_min: number; start_time: string; end_time: string; asset_id: string | null; active: boolean };
type Point = { id: string; name: string; tag_uid: string | null };
type Run = { id: string; patrol_id: string; asset_id: string | null; started_at: string; finished_at: string | null; status: string };
type Comp = { patrol_id: string; name: string; runs: number; completed: number; checks: number; expected_checks: number };
const RUN: Record<string, string> = { in_progress: "En curso", completed: "Completa", incomplete: "Incompleta" };
const newTag = () => crypto.getRandomValues(new Uint32Array(2)).reduce((s, n) => s + n.toString(36), "").toUpperCase().slice(0, 10);

/** AV-04 — Rondas: puntos con QR o NFC que el vigilador marca en orden. */
export default function PatrolsScreen() {
  const me = useMe();
  const refs = useRefs(["asset"]);
  const edit = canConfig(me.role);
  const [patrols, setPatrols] = useState<Patrol[]>([]);
  const [points, setPoints] = useState<Point[]>([]);
  const [runs, setRuns] = useState<Run[]>([]);
  const [comp, setComp] = useState<Comp[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [labels, setLabels] = useState<{ name: string; tag: string; svg: string }[] | null>(null);
  const [f, setF] = useState({ name: "", points: [] as string[], frequency_min: 120, tolerance_min: 30, start_time: "00:00", end_time: "23:59", asset_id: "" });

  function load() {
    db.from("patrol").select("*").order("name").then(({ data }: { data: Patrol[] | null }) => setPatrols(data ?? []));
    db.from("control_point").select("id,name,tag_uid").order("name").then(({ data }: { data: Point[] | null }) => setPoints(data ?? []));
    db.from("patrol_run").select("*").order("started_at", { ascending: false }).limit(30).then(({ data }: { data: Run[] | null }) => setRuns(data ?? []));
    supabase.rpc("patrol_compliance", { p_from: new Date(Date.now() - 7 * 864e5).toISOString(), p_to: new Date().toISOString() })
      .then(({ data }) => setComp((data ?? []) as Comp[]));
  }
  useEffect(load, []);
  const pname = (id: string) => points.find((p) => p.id === id)?.name ?? "?";

  async function create(e: FormEvent) {
    e.preventDefault();
    if (!f.points.length) return setErr("Elegí al menos un punto, en el orden de la ronda.");
    // Los puntos sin tag reciben uno nuevo para poder imprimir su QR o grabarlo en el NFC.
    for (const id of f.points.filter((id) => !points.find((p) => p.id === id)?.tag_uid)) {
      const { error } = await db.from("control_point").update({ tag_uid: newTag() }).eq("id", id);
      if (error) return setErr(errText(error));
    }
    const { error } = await db.from("patrol").insert({ ...f, asset_id: f.asset_id || null, company_id: me.company_id });
    if (error) return setErr(errText(error));
    setF({ ...f, name: "", points: [] }); setErr(null); load();
  }
  async function toggle(p: Patrol) {
    const { error } = await db.from("patrol").update({ active: !p.active }).eq("id", p.id);
    if (error) setErr(errText(error)); else load();
  }
  async function printLabels(p: Patrol) {
    const { data } = await db.from("control_point").select("id,name,tag_uid").in("id", p.points);
    const list = p.points.map((id) => (data as Point[]).find((x) => x.id === id)!).filter((x) => x?.tag_uid);
    setLabels(await Promise.all(list.map(async (x) => ({ name: x.name, tag: x.tag_uid!,
      svg: await QRCode.toString(`avoir:cp:${x.tag_uid}`, { type: "svg", margin: 1, width: 160 }) }))));
    setTimeout(() => window.print(), 300);
  }

  if (labels) return (
    <div className="page">
      <div className="no-print toolbar"><button className="btn" onClick={() => setLabels(null)}>Volver</button><span className="muted">Imprimí y pegá cada etiqueta en su punto. El mismo código se puede grabar en un tag NFC.</span></div>
      <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fill, minmax(200px, 1fr))", gap: 16 }}>
        {labels.map((l) => (
          <div key={l.tag} className="card" style={{ textAlign: "center", breakInside: "avoid" }}>
            <div dangerouslySetInnerHTML={{ __html: l.svg }} />
            <b>{l.name}</b><div className="hint">avoir:cp:{l.tag}</div>
          </div>))}
      </div>
    </div>
  );

  return (
    <div className="page narrow">
      <PageHead title="Rondas" sub="Recorridos de control: el vigilador marca cada punto con su teléfono (QR o NFC). El sistema valida que esté en el lugar y avisa si se saltea un punto, si la ronda no se inicia a tiempo o si queda incompleta." />
      {err && <div className="inline-err" role="alert">{err}</div>}

      <section className="card">
        <h2>Cumplimiento de los últimos 7 días</h2>
        {comp.length ? (
          <div className="tbl-wrap"><table className="tbl">
            <thead><tr><th>Ronda</th><th className="r">Corridas</th><th className="r">Completas</th><th className="r">Puntos marcados</th><th className="r">Cumplimiento</th></tr></thead>
            <tbody>{comp.map((c) => (
              <tr key={c.patrol_id}><td>{c.name}</td><td className="r">{c.runs}</td><td className="r">{c.completed}</td>
                <td className="r">{c.checks} / {c.expected_checks}</td>
                <td className="r"><b>{c.expected_checks ? Math.round((100 * c.checks) / c.expected_checks) : 0}%</b></td></tr>))}
            </tbody></table></div>
        ) : <Empty icon={Footprints} title="Todavía no hay rondas">Creá la primera abajo eligiendo los puntos de control en orden.</Empty>}
      </section>

      <section className="card">
        <h2>Rondas configuradas</h2>
        {patrols.map((p) => (
          <div key={p.id} className="toolbar" style={{ borderBottom: "1px solid var(--line)", padding: "8px 0" }}>
            <div style={{ flex: 1 }}>
              <b>{p.name}</b>{!p.active && <span className="hint"> · pausada</span>}
              <div className="hint">{p.points.map(pname).join(" → ")}</div>
              <div className="hint">Cada {p.frequency_min} min (tolerancia {p.tolerance_min}) · {p.start_time.slice(0, 5)} a {p.end_time.slice(0, 5)} · {refs.asset.get(p.asset_id ?? "") ?? "cualquier persona"}</div>
            </div>
            <button className="btn sm" onClick={() => printLabels(p)}><Printer size={14} /> Etiquetas QR</button>
            {edit && <button className="btn sm ghost" onClick={() => toggle(p)}>{p.active ? "Pausar" : "Activar"}</button>}
          </div>))}
      </section>

      {edit && (
        <section className="card">
          <h2>Nueva ronda</h2>
          <form onSubmit={create} style={{ display: "grid", gap: 10 }}>
            <label className="field">Nombre<input value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="Ronda perimetral" required /></label>
            <fieldset style={{ border: 0, padding: 0 }}>
              <legend className="hint">Puntos, en el orden en que se recorren (clic para agregar o quitar)</legend>
              <div className="toolbar">{points.map((p) => {
                const i = f.points.indexOf(p.id);
                return <button type="button" key={p.id} className={"btn sm" + (i >= 0 ? " primary" : "")}
                  onClick={() => setF({ ...f, points: i >= 0 ? f.points.filter((x) => x !== p.id) : [...f.points, p.id] })}>
                  {i >= 0 ? `${i + 1}. ` : ""}{p.name}{p.tag_uid ? <TagIcon size={12} /> : null}</button>;
              })}</div>
              {!points.length && <p className="hint">Primero cargá puntos de control en Configuración → Puntos de control.</p>}
            </fieldset>
            <div className="toolbar">
              <label className="field">Cada (min)<input type="number" min={15} max={1440} value={f.frequency_min} onChange={(e) => setF({ ...f, frequency_min: +e.target.value })} /></label>
              <label className="field">Tolerancia (min)<input type="number" min={5} max={240} value={f.tolerance_min} onChange={(e) => setF({ ...f, tolerance_min: +e.target.value })} /></label>
              <label className="field">Desde<input type="time" value={f.start_time} onChange={(e) => setF({ ...f, start_time: e.target.value })} /></label>
              <label className="field">Hasta<input type="time" value={f.end_time} onChange={(e) => setF({ ...f, end_time: e.target.value })} /></label>
              <label className="field">Asignada a
                <select value={f.asset_id} onChange={(e) => setF({ ...f, asset_id: e.target.value })}>
                  <option value="">Cualquier persona</option>{[...refs.asset].map(([id, n]) => <option key={id} value={id}>{n}</option>)}
                </select></label>
            </div>
            <div><button className="btn primary" type="submit">Crear ronda</button></div>
          </form>
        </section>
      )}

      <section className="card">
        <h2>Últimas corridas</h2>
        {runs.length ? (
          <div className="tbl-wrap"><table className="tbl">
            <thead><tr><th>Ronda</th><th>Persona</th><th>Inicio</th><th>Fin</th><th>Estado</th></tr></thead>
            <tbody>{runs.map((r) => (
              <tr key={r.id}><td>{patrols.find((p) => p.id === r.patrol_id)?.name}</td><td>{refs.asset.get(r.asset_id ?? "") ?? "—"}</td>
                <td>{fmtDateTime(r.started_at)}</td><td>{fmtDateTime(r.finished_at)}</td><td>{RUN[r.status] ?? r.status}</td></tr>))}
            </tbody></table></div>
        ) : <p className="hint">Sin corridas todavía.</p>}
      </section>
    </div>
  );
}
