import { useEffect, useMemo, useState } from "react";
import { CalendarClock, Plus, X, Trash2, Lock, Search, Copy } from "lucide-react";
import { supabase } from "../lib/supabase";
import { assetName } from "../lib/data";
import { canConfig, errText, useMe } from "../lib/me";
import { DAYS, formatRanges, parseRanges, summarize, type DayKey, type Rules } from "../lib/schedule";
import { Empty, PageHead } from "../components/ui";

type Schedule = { id: string; name: string; rules: Rules; auto_end: boolean; late_alert_min: number | null };
type Asset = { id: string; person_name: string | null; alias: string | null; cargo: string | null };
type Draft = { id?: string; name: string; days: Record<DayKey, string>; auto_end: boolean; late: string; assets: Set<string> };

const WEEKDAYS: DayKey[] = ["tue", "wed", "thu", "fri"];

export default function SchedulesScreen() {
  const me = useMe();
  const edit = canConfig(me.role);
  const [rows, setRows] = useState<Schedule[] | null>(null);
  const [links, setLinks] = useState<{ asset_id: string; schedule_id: string }[]>([]);
  const [assets, setAssets] = useState<Asset[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [draft, setDraft] = useState<Draft | null>(null);

  async function load() {
    const [s, l, a] = await Promise.all([
      supabase.from("work_schedule").select("id,name,rules,auto_end,late_alert_min" as "*").order("name"),
      supabase.from("asset_schedule").select("asset_id,schedule_id"),
      supabase.from("asset").select("id,person_name,alias,cargo").eq("active", true).order("person_name"),
    ]);
    setErr(errText(s.error ?? l.error ?? a.error));
    setRows((s.data ?? []) as unknown as Schedule[]);
    setLinks(l.data ?? []);
    setAssets(a.data ?? []);
  }
  useEffect(() => { load(); }, []);

  const assigned = (id: string) => links.filter((l) => l.schedule_id === id).map((l) => l.asset_id);

  function open(s?: Schedule) {
    setErr(null);
    setDraft({
      id: s?.id, name: s?.name ?? "", auto_end: s?.auto_end ?? false, late: s?.late_alert_min ? String(s.late_alert_min) : "", assets: new Set(s ? assigned(s.id) : []),
      days: Object.fromEntries(DAYS.map(([k]) => [k, s ? formatRanges(s.rules?.[k]) : WEEKDAYS.includes(k) || k === "mon" ? "09:00–18:00" : ""])) as Record<DayKey, string>,
    });
  }

  async function save(d: Draft): Promise<string | null> {
    const rules: Rules = {};
    for (const [k] of DAYS) {
      const r = parseRanges(d.days[k]);
      if ("error" in r) return r.error;
      if (r.ranges.length) rules[k] = r.ranges;
    }
    const body = { name: d.name.trim(), rules, auto_end: d.auto_end, late_alert_min: d.late ? Number(d.late) : null };
    const res = d.id
      ? await supabase.from("work_schedule").update(body).eq("id", d.id).select("id").single()
      : await supabase.from("work_schedule").insert({ ...body, company_id: me.company_id! }).select("id").single();
    if (res.error) return errText(res.error);
    const id = res.data.id;
    const before = new Set(d.id ? assigned(d.id) : []);
    const add = [...d.assets].filter((a) => !before.has(a));
    const drop = [...before].filter((a) => !d.assets.has(a));
    const [ins, del] = await Promise.all([
      add.length ? supabase.from("asset_schedule").insert(add.map((asset_id) => ({ asset_id, schedule_id: id }))) : null,
      drop.length ? supabase.from("asset_schedule").delete().eq("schedule_id", id).in("asset_id", drop) : null,
    ]);
    const e = ins?.error ?? del?.error;
    load();
    if (e) return `La jornada se guardó, pero no la asignación: ${errText(e)}`;
    setDraft(null);
    return null;
  }

  async function remove(d: Draft) {
    if (!d.id || !confirm(`¿Borrar la jornada “${d.name}”? Se quita de ${d.assets.size} activos.`)) return;
    const { error } = await supabase.from("work_schedule").delete().eq("id", d.id);
    if (error) return setErr(errText(error));
    setDraft(null);
    load();
  }

  return (
    <div className="page">
      <PageHead title="Jornadas" sub="Horarios de trabajo por día y a quién se aplican.">
        {edit && <button className="btn primary" onClick={() => open()}><Plus size={15} /> Nueva jornada</button>}
      </PageHead>
      {err && !draft && <div className="inline-err" role="alert">{err}</div>}
      {!edit && me.role && <p className="ro-note"><Lock size={14} aria-hidden="true" /> Solo lectura: las jornadas las configuran administradores.</p>}
      <div className={draft ? "split" : ""}>
        <section className="card">
          {rows && !rows.length ? (
            <Empty icon={CalendarClock} title="Sin jornadas">{edit ? "Creá una con “Nueva jornada”: horarios por día y a qué activos se aplica." : "Todavía no hay jornadas configuradas."}</Empty>
          ) : (
            <div className="tbl-wrap">
              <table className="tbl">
                <thead><tr><th>Jornada</th><th>Horario</th><th className="r">Activos</th><th>Cierre automático</th></tr></thead>
                <tbody>
                  {(rows ?? []).map((s) => (
                    <tr key={s.id} className={(draft?.id === s.id ? "sel " : "") + (edit ? "pick-row" : "")} onClick={edit ? () => open(s) : undefined}>
                      <td>{edit ? <button className="rowbtn" onClick={(e) => { e.stopPropagation(); open(s); }}><b>{s.name}</b></button> : <b>{s.name}</b>}</td>
                      <td className="num">{summarize(s.rules)}</td>
                      <td className="r num">{assigned(s.id).length}</td>
                      <td>{s.auto_end ? "Sí" : <span className="muted">No</span>}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
        {draft && <Editor key={draft.id ?? "new"} draft={draft} assets={assets} onSave={save} onDelete={remove} onClose={() => setDraft(null)} />}
      </div>
      <Exceptions edit={edit} assets={assets} companyId={me.company_id} />
    </div>
  );
}

// Excepciones al horario: las carga la empresa, no el empleado. La app las recibe ya
// aplicadas (app_my_schedule): feriado/ausencia/licencia cortan el seguimiento, "extra" lo suma.
type Kind = "holiday" | "absence" | "leave" | "extra";
type Exc = { id: string; asset_id: string | null; kind: Kind; starts_at: string; ends_at: string; note: string | null };
const KIND: Record<Kind, string> = { holiday: "Feriado", absence: "Ausencia", leave: "Licencia", extra: "Horas extra" };
const fmt = (t: string) => new Date(t).toLocaleString("es-AR", { dateStyle: "short", timeStyle: "short" });

function Exceptions({ edit, assets, companyId }: { edit: boolean; assets: Asset[]; companyId: string | null | undefined }) {
  const [rows, setRows] = useState<Exc[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [f, setF] = useState({ kind: "holiday" as Kind, asset_id: "", from: "", to: "", note: "" });

  async function load() {
    const { data, error } = await supabase.from("schedule_exception").select("id,asset_id,kind,starts_at,ends_at,note")
      .gte("ends_at", new Date(Date.now() - 7 * 864e5).toISOString()).order("starts_at");
    setErr(errText(error));
    setRows((data ?? []) as Exc[]);
  }
  useEffect(() => { load(); }, []);

  async function add(e: React.FormEvent) {
    e.preventDefault();
    if (new Date(f.to) <= new Date(f.from)) return setErr("El fin tiene que ser posterior al inicio.");
    const { error } = await supabase.from("schedule_exception").insert({
      company_id: companyId!, kind: f.kind, asset_id: f.asset_id || null, note: f.note.trim() || null,
      starts_at: new Date(f.from).toISOString(), ends_at: new Date(f.to).toISOString(),
    });
    if (error) return setErr(errText(error));
    setErr(null);
    setF({ ...f, from: "", to: "", note: "" });
    load();
  }

  async function del(x: Exc) {
    if (!confirm(`¿Borrar ${KIND[x.kind].toLowerCase()} del ${fmt(x.starts_at)}?`)) return;
    const { error } = await supabase.from("schedule_exception").delete().eq("id", x.id);
    if (error) return setErr(errText(error));
    load();
  }

  const who = (id: string | null) => (id ? assetName(assets.find((a) => a.id === id)) : "Toda la empresa");
  return (
    <section className="card" style={{ marginTop: 16 }}>
      <header style={{ padding: "12px 16px" }}>
        <h2>Excepciones</h2>
        <p className="hint">Feriados, ausencias y licencias cortan el seguimiento; las horas extra lo suman. El empleado no puede cargarlas.</p>
      </header>
      {err && <div className="inline-err" role="alert">{err}</div>}
      {edit && (
        <form className="form" onSubmit={add} style={{ display: "flex", flexWrap: "wrap", gap: 8, alignItems: "end", padding: "0 16px 12px" }}>
          <label className="field"><span>Tipo</span>
            <select value={f.kind} onChange={(e) => setF({ ...f, kind: e.target.value as Kind })}>
              {(Object.keys(KIND) as Kind[]).map((k) => <option key={k} value={k}>{KIND[k]}</option>)}
            </select>
          </label>
          <label className="field"><span>A quién</span>
            <select value={f.asset_id} onChange={(e) => setF({ ...f, asset_id: e.target.value })}>
              <option value="">Toda la empresa</option>
              {assets.map((a) => <option key={a.id} value={a.id}>{assetName(a)}</option>)}
            </select>
          </label>
          <label className="field"><span>Desde</span><input type="datetime-local" required value={f.from} onChange={(e) => setF({ ...f, from: e.target.value })} /></label>
          <label className="field"><span>Hasta</span><input type="datetime-local" required value={f.to} onChange={(e) => setF({ ...f, to: e.target.value })} /></label>
          <label className="field"><span>Nota</span><input value={f.note} maxLength={120} onChange={(e) => setF({ ...f, note: e.target.value })} placeholder="Opcional" /></label>
          <button className="btn primary"><Plus size={15} /> Agregar</button>
        </form>
      )}
      {!rows.length ? <p className="hint" style={{ padding: "0 16px 16px" }}>Sin excepciones próximas.</p> : (
        <div className="tbl-wrap">
          <table className="tbl">
            <thead><tr><th>Tipo</th><th>A quién</th><th>Desde</th><th>Hasta</th><th>Nota</th>{edit && <th />}</tr></thead>
            <tbody>
              {rows.map((x) => (
                <tr key={x.id}>
                  <td>{KIND[x.kind]}</td><td>{who(x.asset_id)}</td><td className="num">{fmt(x.starts_at)}</td><td className="num">{fmt(x.ends_at)}</td>
                  <td className="muted">{x.note}</td>
                  {edit && <td className="r"><button className="icon-btn" onClick={() => del(x)} aria-label="Borrar excepción"><Trash2 size={15} /></button></td>}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

function Editor({ draft, assets, onSave, onDelete, onClose }: {
  draft: Draft; assets: Asset[]; onSave: (d: Draft) => Promise<string | null>; onDelete: (d: Draft) => void; onClose: () => void;
}) {
  const [d, setD] = useState(draft);
  const [q, setQ] = useState("");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const dayErr = useMemo(() => Object.fromEntries(DAYS.map(([k]) => {
    const r = parseRanges(d.days[k]);
    return [k, "error" in r ? r.error : null];
  })) as Record<DayKey, string | null>, [d.days]);
  const bad = Object.values(dayErr).some(Boolean);
  const shown = assets.filter((a) => !q || `${assetName(a)} ${a.cargo ?? ""}`.toLowerCase().includes(q.toLowerCase()));

  function toggle(id: string) {
    const s = new Set(d.assets);
    if (s.has(id)) s.delete(id); else s.add(id);
    setD({ ...d, assets: s });
  }

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setErr(await onSave(d));
    setBusy(false);
  }

  return (
    <aside className="card editor" aria-label={d.id ? "Editar jornada" : "Nueva jornada"}>
      <header>
        <div><h2>{d.id ? draft.name : "Nueva jornada"}</h2><p>Dejá un día vacío si es franco.</p></div>
        <button className="icon-btn" onClick={onClose} aria-label="Cerrar editor"><X size={16} /></button>
      </header>
      <form className="form" onSubmit={submit}>
        <label className="field"><span>Nombre</span><input value={d.name} onChange={(e) => setD({ ...d, name: e.target.value })} maxLength={80} required placeholder="Ej.: Turno mañana" autoFocus={!d.id} /></label>
        <fieldset className="week" style={{ border: 0, padding: 0, margin: 0 }}>
          <legend className="field" style={{ marginBottom: 6 }}><span>Horarios <span className="hint">· varios rangos separados por coma</span></span></legend>
          {DAYS.map(([k, label]) => (
            <label key={k}>
              <span>{label}</span>
              <input value={d.days[k]} onChange={(e) => setD({ ...d, days: { ...d.days, [k]: e.target.value } })} placeholder="Franco" aria-invalid={!!dayErr[k]} spellCheck={false} />
              {dayErr[k] && <span className="field-err">{dayErr[k]}</span>}
            </label>
          ))}
          <button type="button" className="btn sm ghost" style={{ justifySelf: "start" }}
                  onClick={() => setD({ ...d, days: { ...d.days, ...Object.fromEntries(WEEKDAYS.map((k) => [k, d.days.mon])) } })}>
            <Copy size={13} /> Copiar el lunes de martes a viernes
          </button>
        </fieldset>
        <label className="chk"><input type="checkbox" checked={d.auto_end} onChange={(e) => setD({ ...d, auto_end: e.target.checked })} /> Cerrar la jornada automáticamente al terminar el horario</label>
        <label className="field">Avisar si alguien no fichó a los… (minutos, vacío = no avisar)
          <input type="number" min={5} max={240} value={d.late} onChange={(e) => setD({ ...d, late: e.target.value })} placeholder="15" /></label>
        <div className="field">
          <span>Se aplica a <span className="hint">· {d.assets.size} {d.assets.size === 1 ? "activo" : "activos"}</span></span>
          {assets.length > 8 && (
            <label className="search">
              <Search size={15} aria-hidden="true" />
              <input type="search" placeholder="Buscar activo" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Buscar activo" style={{ width: "100%" }} />
            </label>
          )}
          {!assets.length ? <p className="hint">No hay activos para asignar.</p> : (
            <ul className="pick" aria-label="Activos">
              {shown.map((a) => (
                <li key={a.id}><label><input type="checkbox" checked={d.assets.has(a.id)} onChange={() => toggle(a.id)} />{assetName(a)}<small>{a.cargo}</small></label></li>
              ))}
              {!shown.length && <li className="hint" style={{ padding: 8 }}>Ningún activo coincide.</li>}
            </ul>
          )}
        </div>
        {err && <div className="inline-err" role="alert">{err}</div>}
        <div className="actions">
          <button className="btn primary" disabled={busy || bad || !d.name.trim()}>{busy ? "Guardando…" : d.id ? "Guardar cambios" : "Crear jornada"}</button>
          <button type="button" className="btn ghost" onClick={onClose}>Cancelar</button>
          <span className="sp" />
          {d.id && <button type="button" className="icon-btn" onClick={() => onDelete(d)} aria-label="Borrar jornada" title="Borrar jornada"><Trash2 size={16} /></button>}
        </div>
      </form>
    </aside>
  );
}
