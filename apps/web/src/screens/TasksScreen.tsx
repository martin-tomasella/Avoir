import { useEffect, useMemo, useRef, useState } from "react";
import { ListChecks, Plus, X, Lock, LayoutGrid, List, MapPin, Clock, User, Pencil, Ban, ClipboardList } from "lucide-react";
import { supabase } from "../lib/supabase";
import { assetName } from "../lib/data";
import { canTasks, errText, useMe } from "../lib/me";
import { fmtVal, readSchema } from "../lib/forms";
import { osmUrl, parsePoint } from "../lib/geo";
import { fmtDuration } from "../lib/telemetry";
import type { Database } from "../lib/database.types";
import { Empty, PageHead } from "../components/ui";

type Status = Database["public"]["Enums"]["task_status"];
type Task = {
  id: string; title: string | null; description: string | null; type: string | null; status: Status;
  asset_id: string | null; control_point_id: string | null; scheduled_at: string | null; form_template_id: string | null;
  started_at: string | null; finished_at: string | null; notes: string | null; created_at: string;
  priority: Priority; type_id: string | null; number: number;
};
type Priority = "low" | "normal" | "high" | "critical";
type TType = { id: string; name: string; color: string; form_template_id: string | null };
const PRIORITY: [Priority, string, string][] = [["critical", "Crítica", "t-alarm"], ["high", "Alta", "t-recent"], ["normal", "Normal", "t-accent"], ["low", "Baja", "t-offline"]];
const P_LABEL = Object.fromEntries(PRIORITY.map(([k, l]) => [k, l])) as Record<Priority, string>;
const P_TAG = Object.fromEntries(PRIORITY.map(([k, , c]) => [k, c])) as Record<Priority, string>;
const P_COLOR: Record<Priority, string> = { critical: "var(--alarm)", high: "var(--recent)", normal: "var(--accent)", low: "var(--line-strong)" };
const ticket = (n: number) => `#${String(n).padStart(4, "0")}`;
type Opt = { id: string; name: string };
type Tpl = Opt & { published: boolean; schema: unknown };
type Draft = { id?: string; status: Status; title: string; description: string; type_id: string; priority: Priority; asset_id: string; control_point_id: string; scheduled: string; form_template_id: string };

const STATUS: [Status, string, string][] = [
  ["pending", "Pendiente", "t-offline"], ["assigned", "Asignada", "t-accent"], ["in_progress", "En curso", "t-recent"],
  ["done", "Hecha", "t-online"], ["cancelled", "Cancelada", "t-off"],
];
const S_LABEL = Object.fromEntries(STATUS.map(([k, l]) => [k, l])) as Record<Status, string>;
const S_TAG = Object.fromEntries(STATUS.map(([k, , c]) => [k, c])) as Record<Status, string>;
const COLS = "id,title,description,type,status,asset_id,control_point_id,scheduled_at,form_template_id,started_at,finished_at,notes,created_at,priority,type_id,number";
const MAX = 500;

const toLocal = (iso: string | null) => iso ? new Date(new Date(iso).getTime() - new Date(iso).getTimezoneOffset() * 60000).toISOString().slice(0, 16) : "";
const dayKey = (iso: string) => toLocal(iso).slice(0, 10);
const when = (iso: string | null) => iso ? new Date(iso).toLocaleString("es-AR", { hourCycle: "h23", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" }) : "—";
const open = (s: Status) => s === "pending" || s === "assigned";

export default function TasksScreen() {
  const me = useMe();
  const edit = canTasks(me.role);
  const [tasks, setTasks] = useState<Task[] | null>(null);
  const [assets, setAssets] = useState<Opt[]>([]);
  const [points, setPoints] = useState<Opt[]>([]);
  const [tpls, setTpls] = useState<Tpl[]>([]);
  const [ttypes, setTtypes] = useState<TType[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [view, setView] = useState<"board" | "list">("board");
  const [fStatus, setFStatus] = useState<Status | "">("");
  const [fAsset, setFAsset] = useState("");
  const [fDay, setFDay] = useState("");
  const [sel, setSel] = useState<string | null>(null);
  const [draft, setDraft] = useState<Draft | null>(null);
  const t = useRef<ReturnType<typeof setTimeout>>();

  async function loadTasks() {
    const { data, error } = await supabase.from("task").select(COLS).order("created_at", { ascending: false }).limit(MAX);
    if (error) setErr(errText(error));
    setTasks((data ?? []) as Task[]);
  }

  useEffect(() => {
    loadTasks();
    Promise.all([
      supabase.from("asset").select("id,person_name,alias").eq("active", true).order("person_name"),
      supabase.from("control_point").select("id,name").order("name"),
      supabase.from("form_template").select("id,name,published,schema").order("name"),
      supabase.from("task_type").select("id,name,color,form_template_id").order("name"),
    ]).then(([a, c, f, tt]) => {
      setTtypes((tt.data ?? []) as TType[]);
      setAssets((a.data ?? []).map((x) => ({ id: x.id, name: assetName(x) })));
      setPoints(c.data ?? []);
      setTpls((f.data ?? []) as Tpl[]);
    });
    // ponytail: ante cualquier cambio se recarga la lista entera (≤ 500); con mucho volumen, aplicar el payload.
    const soon = () => { clearTimeout(t.current); t.current = setTimeout(loadTasks, 400); };
    const ch = supabase.channel("tasks")
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "task" }, soon)
      .on("postgres_changes", { event: "UPDATE", schema: "public", table: "task" }, soon)
      .subscribe((s) => { if (s === "SUBSCRIBED") soon(); });
    return () => { clearTimeout(t.current); supabase.removeChannel(ch); };
  }, []);

  const aName = useMemo(() => new Map(assets.map((a) => [a.id, a.name])), [assets]);
  const pName = useMemo(() => new Map(points.map((p) => [p.id, p.name])), [points]);
  const list = (tasks ?? []).filter((x) =>
    (!fAsset || x.asset_id === fAsset) && (!fDay || (x.scheduled_at && dayKey(x.scheduled_at) === fDay)) &&
    (view === "board" || !fStatus || x.status === fStatus));
  const prio = (x: Task) => PRIORITY.findIndex(([k]) => k === x.priority);
  const byStatus = (s: Status) => list.filter((x) => x.status === s)
    .sort((a, b) => prio(a) - prio(b) || (a.scheduled_at ?? "9").localeCompare(b.scheduled_at ?? "9") || b.created_at.localeCompare(a.created_at));
  const tName = useMemo(() => new Map(ttypes.map((x) => [x.id, x])), [ttypes]);
  const current = tasks?.find((x) => x.id === sel) ?? null;

  function startNew() {
    setSel(null); setErr(null);
    setDraft({ status: "pending", title: "", description: "", type_id: "", priority: "normal", asset_id: fAsset, control_point_id: "", scheduled: "", form_template_id: "" });
  }
  function startEdit(x: Task) {
    setErr(null);
    setDraft({
      id: x.id, status: x.status, title: x.title ?? "", description: x.description ?? "", type_id: x.type_id ?? "", priority: x.priority, asset_id: x.asset_id ?? "",
      control_point_id: x.control_point_id ?? "", scheduled: toLocal(x.scheduled_at), form_template_id: x.form_template_id ?? "",
    });
  }
  const pick = (x: Task) => { setDraft(null); setSel(x.id); };

  async function save(d: Draft): Promise<string | null> {
    const body = {
      title: d.title.trim(), description: d.description.trim() || null,
      type_id: d.type_id || null, type: tName.get(d.type_id)?.name ?? null, priority: d.priority,
      asset_id: d.asset_id || null, control_point_id: d.control_point_id || null, form_template_id: d.form_template_id || null,
      scheduled_at: d.scheduled ? new Date(d.scheduled).toISOString() : null,
      // Asignar un activo pasa la tarea a "asignada"; quitarlo la devuelve a "pendiente".
      status: open(d.status) ? (d.asset_id ? "assigned" : "pending") as Status : d.status,
    };
    const res = d.id
      ? await supabase.from("task").update(body).eq("id", d.id).select("id").single()
      : await supabase.from("task").insert({ ...body, company_id: me.company_id! }).select("id").single();
    if (res.error) return errText(res.error);
    setDraft(null);
    setSel(res.data.id);
    loadTasks();
    return null;
  }

  async function cancel(x: Task) {
    if (!confirm(`¿Cancelar “${x.title ?? "la tarea"}”? La persona deja de verla en la app.`)) return;
    const { error } = await supabase.from("task").update({ status: "cancelled" }).eq("id", x.id);
    setErr(errText(error));
    if (!error) loadTasks();
  }

  const panel = draft ? <TaskEditor key={draft.id ?? "new"} draft={draft} assets={assets} points={points} tpls={tpls} types={ttypes} onSave={save} onClose={() => setDraft(null)} />
    : current ? <TaskDetail key={current.id} t={current} asset={aName.get(current.asset_id ?? "")} place={pName.get(current.control_point_id ?? "")}
        tpl={tpls.find((f) => f.id === current.form_template_id)} edit={edit} onEdit={() => startEdit(current)} onCancel={() => cancel(current)} onClose={() => setSel(null)} />
    : null;

  return (
    <div className="page">
      <PageHead title="Tareas" sub={tasks ? `${tasks.filter((x) => open(x.status) || x.status === "in_progress").length} abiertas · se actualiza en vivo cuando la app las inicia o termina` : "Cargando…"}>
        {edit && <button className="btn primary" onClick={startNew}><Plus size={15} /> Nueva tarea</button>}
      </PageHead>
      {err && <div className="inline-err" role="alert">{err}</div>}
      {!edit && me.role && <p className="ro-note"><Lock size={14} aria-hidden="true" /> Solo lectura: tu rol puede ver las tareas pero no crearlas ni cambiarlas.</p>}

      <div className="filters" role="group" aria-label="Filtros">
        <div className="seg" role="group" aria-label="Vista">
          <button className={view === "board" ? "on" : ""} aria-pressed={view === "board"} onClick={() => setView("board")}><LayoutGrid size={13} /> Tablero</button>
          <button className={view === "list" ? "on" : ""} aria-pressed={view === "list"} onClick={() => setView("list")}><List size={13} /> Lista</button>
        </div>
        {view === "list" && (
          <label className="field"><span>Estado</span>
            <select value={fStatus} onChange={(e) => setFStatus(e.target.value as Status | "")}>
              <option value="">Todos</option>
              {STATUS.map(([k, l]) => <option key={k} value={k}>{l}</option>)}
            </select>
          </label>
        )}
        <label className="field"><span>Activo</span>
          <select value={fAsset} onChange={(e) => setFAsset(e.target.value)}>
            <option value="">Todos</option>
            {assets.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
          </select>
        </label>
        <label className="field"><span>Programada para</span><input type="date" value={fDay} onChange={(e) => setFDay(e.target.value)} /></label>
        {(fAsset || fDay || fStatus) && <button className="btn sm ghost" onClick={() => { setFAsset(""); setFDay(""); setFStatus(""); }}>Limpiar filtros</button>}
        {tasks && tasks.length >= MAX && <span className="hint">Se muestran las últimas {MAX}.</span>}
      </div>

      <div className={panel ? "split" : ""}>
        {tasks && !tasks.length ? (
          <section className="card"><Empty icon={ListChecks} title="Todavía no hay tareas">{edit ? "Creá una con “Nueva tarea”. Al asignarla a un activo aparece en su app." : "Cuando se creen, aparecen acá."}</Empty></section>
        ) : view === "board" ? (
          <div className="board">
            {STATUS.map(([s, label]) => {
              const items = byStatus(s);
              return (
                <section key={s} className="col" aria-label={label}>
                  <h2><span className={`tag ${S_TAG[s]}`}>{label}</span><span className="count">{items.length}</span></h2>
                  {!items.length && <p className="muted">Nada por acá.</p>}
                  {items.map((x) => <TaskCard key={x.id} t={x} tt={tName.get(x.type_id ?? "")} on={sel === x.id} asset={aName.get(x.asset_id ?? "")} place={pName.get(x.control_point_id ?? "")} onClick={() => pick(x)} />)}
                </section>
              );
            })}
          </div>
        ) : (
          <section className="card">
            {!list.length ? <Empty icon={ListChecks} title="Ninguna tarea coincide">Probá con otros filtros.</Empty> : (
              <div className="tbl-wrap">
                <table className="tbl">
                  <thead><tr><th>Ticket</th><th>Tarea</th><th>Prioridad</th><th>Estado</th><th>Activo</th><th>Lugar</th><th>Programada</th></tr></thead>
                  <tbody>
                    {[...list].sort((a, b) => (b.scheduled_at ?? b.created_at).localeCompare(a.scheduled_at ?? a.created_at)).map((x) => (
                      <tr key={x.id} className={"pick-row" + (sel === x.id ? " sel" : "")} onClick={() => pick(x)}>
                        <td className="num">{ticket(x.number)}</td>
                        <td><button className="rowbtn" onClick={(e) => { e.stopPropagation(); pick(x); }}><b>{x.title || "Sin título"}</b></button>{x.type && <div className="small muted">{x.type}</div>}</td>
                        <td><span className={`tag ${P_TAG[x.priority]}`}>{P_LABEL[x.priority]}</span></td>
                        <td><span className={`tag ${S_TAG[x.status]}`}>{S_LABEL[x.status]}</span></td>
                        <td>{aName.get(x.asset_id ?? "") ?? <span className="muted">Sin asignar</span>}</td>
                        <td>{pName.get(x.control_point_id ?? "") ?? <span className="muted">—</span>}</td>
                        <td className="num">{when(x.scheduled_at)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </section>
        )}
        {panel}
      </div>
    </div>
  );
}

function TaskCard({ t, tt, on, asset, place, onClick }: { t: Task; tt?: TType; on: boolean; asset?: string; place?: string; onClick: () => void }) {
  const late = open(t.status) && t.scheduled_at && new Date(t.scheduled_at).getTime() < Date.now();
  return (
    <button className={"tcard" + (on ? " on" : "") + (late ? " late" : "")} onClick={onClick} aria-current={on ? "true" : undefined}
            style={{ borderLeft: `3px solid ${P_COLOR[t.priority]}` }}>
      <span className="num" style={{ color: tt?.color ?? "var(--muted)", fontWeight: 600 }}>{ticket(t.number)} · {(tt?.name ?? t.type ?? "Tarea").toUpperCase()}</span>
      <b>{t.title || "Sin título"}</b>
      {t.priority !== "normal" && <span className={`tag ${P_TAG[t.priority]}`} style={{ alignSelf: "flex-start" }}>{P_LABEL[t.priority]}</span>}
      <span><User size={12} aria-hidden="true" />{asset ?? "Sin asignar"}</span>
      {place && <span><MapPin size={12} aria-hidden="true" />{place}</span>}
      {t.scheduled_at && <span className="when num"><Clock size={12} aria-hidden="true" />{when(t.scheduled_at)}{late ? " · atrasada" : ""}</span>}
    </button>
  );
}

function TaskEditor({ draft, assets, points, tpls, types, onSave, onClose }: {
  draft: Draft; assets: Opt[]; points: Opt[]; tpls: Tpl[]; types: TType[]; onSave: (d: Draft) => Promise<string | null>; onClose: () => void;
}) {
  const [d, setD] = useState(draft);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const set = (k: keyof Draft) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement>) => setD({ ...d, [k]: e.target.value });
  const usable = tpls.filter((f) => f.published || f.id === d.form_template_id);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setErr(await onSave(d));
    setBusy(false);
  }

  return (
    <aside className="card editor" aria-label={d.id ? "Editar tarea" : "Nueva tarea"}>
      <header>
        <div><h2>{d.id ? "Editar tarea" : "Nueva tarea"}</h2><p>{d.asset_id ? "Queda asignada y aparece en la app del activo." : "Sin activo queda pendiente de asignar."}</p></div>
        <button className="icon-btn" onClick={onClose} aria-label="Cerrar editor"><X size={16} /></button>
      </header>
      <form className="form" onSubmit={submit}>
        <label className="field"><span>Título</span><input value={d.title} onChange={set("title")} maxLength={140} required placeholder="Ej.: Ronda nocturna en depósito" autoFocus /></label>
        <label className="field"><span>Descripción</span><textarea value={d.description} onChange={set("description")} maxLength={2000} placeholder="Qué hay que hacer y cualquier dato útil" /></label>
        <div className="two">
          <label className="field"><span>Tipología</span>
            <select value={d.type_id} onChange={(e) => {
              const tt = types.find((x) => x.id === e.target.value);
              // el formulario de la tipología se propone si la tarea no tiene uno
              setD({ ...d, type_id: e.target.value, form_template_id: d.form_template_id || tt?.form_template_id || "" });
            }}>
              <option value="">Sin tipología</option>
              {types.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
            </select>
            {!types.length && <span className="hint">Creá tipologías en Tipos de tarea.</span>}
          </label>
          <label className="field"><span>Prioridad</span>
            <select value={d.priority} onChange={set("priority")}>
              {PRIORITY.map(([k, l]) => <option key={k} value={k}>{l}</option>)}
            </select>
          </label>
        </div>
        <label className="field"><span>Programada para</span><input type="datetime-local" value={d.scheduled} onChange={set("scheduled")} /></label>
        <label className="field"><span>Activo</span>
          <select value={d.asset_id} onChange={set("asset_id")}>
            <option value="">Sin asignar</option>
            {assets.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
          </select>
        </label>
        <label className="field"><span>Punto de control</span>
          <select value={d.control_point_id} onChange={set("control_point_id")}>
            <option value="">Ninguno</option>
            {points.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
        </label>
        <label className="field"><span>Formulario requerido</span>
          <select value={d.form_template_id} onChange={set("form_template_id")}>
            <option value="">Ninguno</option>
            {usable.map((f) => <option key={f.id} value={f.id}>{f.name}{f.published ? "" : " (sin publicar)"}</option>)}
          </select>
          {!tpls.some((f) => f.published) && <span className="hint">No hay formularios publicados todavía.</span>}
        </label>
        {err && <div className="inline-err" role="alert">{err}</div>}
        <div className="actions">
          <button className="btn primary" disabled={busy || !d.title.trim()}>{busy ? "Guardando…" : d.id ? "Guardar cambios" : "Crear tarea"}</button>
          <button type="button" className="btn ghost" onClick={onClose}>Cancelar</button>
        </div>
      </form>
    </aside>
  );
}

type Sub = { id: string; ts: string; data: Record<string, unknown>; geom: unknown };

function TaskDetail({ t, asset, place, tpl, edit, onEdit, onCancel, onClose }: {
  t: Task; asset?: string; place?: string; tpl?: Tpl; edit: boolean; onEdit: () => void; onCancel: () => void; onClose: () => void;
}) {
  const [subs, setSubs] = useState<Sub[] | null>(null);
  useEffect(() => {
    supabase.from("form_submission").select("id,ts,data,geom").eq("task_id", t.id).order("ts", { ascending: false })
      .then(({ data }) => setSubs((data ?? []) as Sub[]));
  }, [t.id, t.status]);
  const fields = readSchema(tpl?.schema).fields;
  const label = (k: string) => fields.find((f) => f.key === k)?.label ?? k;
  const dur = t.started_at && t.finished_at ? (new Date(t.finished_at).getTime() - new Date(t.started_at).getTime()) / 1000 : null;

  return (
    <aside className="card editor" aria-label="Detalle de la tarea">
      <header>
        <div><h2>{t.title || "Sin título"}</h2><p><span className={`tag ${S_TAG[t.status]}`}>{S_LABEL[t.status]}</span>{t.type ? ` · ${t.type}` : ""}</p></div>
        <button className="icon-btn" onClick={onClose} aria-label="Cerrar detalle"><X size={16} /></button>
      </header>
      <dl className="kv">
        <div><dt>Activo</dt><dd>{asset ?? "Sin asignar"}</dd></div>
        <div><dt>Lugar</dt><dd>{place ?? "—"}</dd></div>
        <div><dt>Programada</dt><dd className="num">{when(t.scheduled_at)}</dd></div>
        <div><dt>Inicio</dt><dd className="num">{when(t.started_at)}</dd></div>
        <div><dt>Fin</dt><dd className="num">{when(t.finished_at)}{dur != null ? ` · ${fmtDuration(dur)}` : ""}</dd></div>
        <div><dt>Formulario</dt><dd>{tpl?.name ?? "No requiere"}</dd></div>
        {t.description && <div><dt>Descripción</dt><dd>{t.description}</dd></div>}
        <div><dt>Notas de campo</dt><dd>{t.notes || <span className="muted">Sin notas</span>}</dd></div>
      </dl>
      {(t.form_template_id || !!subs?.length) && (
        <section>
          <h3 className="sec-t" style={{ marginTop: 0 }}><ClipboardList size={15} aria-hidden="true" /> Formulario enviado</h3>
          {!subs ? <p className="hint">Cargando…</p> : !subs.length ? <p className="hint">Todavía no se envió.</p> : subs.map((s) => {
            const p = parsePoint(s.geom);
            return (
              <dl className="kv" key={s.id}>
                <div><dt>Enviado</dt><dd className="num">{when(s.ts)}{p && <> · <a href={osmUrl(p)} target="_blank" rel="noreferrer">ver ubicación</a></>}</dd></div>
                {Object.entries(s.data ?? {}).map(([k, v]) => <div key={k}><dt>{label(k)}</dt><dd>{fmtVal(v)}</dd></div>)}
              </dl>
            );
          })}
        </section>
      )}
      {edit && open(t.status) && (
        <div className="actions">
          <button className="btn" onClick={onEdit}><Pencil size={14} /> Editar</button>
          <span className="sp" />
          <button className="btn ghost danger-t" onClick={onCancel}><Ban size={14} /> Cancelar tarea</button>
        </div>
      )}
      {edit && t.status === "in_progress" && (
        <div className="actions"><span className="hint">En curso: la termina la persona desde la app.</span><span className="sp" /><button className="btn ghost danger-t" onClick={onCancel}><Ban size={14} /> Cancelar tarea</button></div>
      )}
    </aside>
  );
}

