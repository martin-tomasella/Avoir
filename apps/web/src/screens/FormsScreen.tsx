import { useEffect, useMemo, useState } from "react";
import { ClipboardList, Plus, Lock, ArrowUp, ArrowDown, Trash2, Download, Inbox, Eye } from "lucide-react";
import { supabase } from "../lib/supabase";
import { href } from "../lib/route";
import { assetName } from "../lib/data";
import { canConfig, errText, useMe } from "../lib/me";
import { FIELD_TYPES, MAX_FIELDS, TYPE_LABEL, cleanSchema, fmtVal, readSchema, slugKey, validateSchema, type FieldType, type FormField } from "../lib/forms";
import { osmUrl, parsePoint } from "../lib/geo";
import { downloadCsv, toCsvTable } from "../lib/csv";
import { Empty, PageHead } from "../components/ui";

type Tpl = { id: string; name: string; published: boolean; schema: unknown };
type Row = FormField & { uid: number; keyTouched: boolean; optText: string };
type Draft = { id?: string; name: string; published: boolean; rows: Row[] };

let uid = 0;
const toRows = (fields: FormField[]): Row[] => fields.map((f) => ({ ...f, uid: ++uid, keyTouched: true, optText: (f.options ?? []).join("\n") }));
const toSchema = (rows: Row[]) => cleanSchema({
  fields: rows.map(({ key, label, type, required, optText }) => ({
    key, label, type, required, ...(type === "select" ? { options: optText.split("\n").map((o) => o.trim()).filter(Boolean) } : {}),
  })),
});

export default function FormsScreen() {
  const me = useMe();
  const edit = canConfig(me.role);
  const [tpls, setTpls] = useState<Tpl[] | null>(null);
  const [sel, setSel] = useState<string | null>(null);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [tab, setTab] = useState<"design" | "subs">("design");
  const [err, setErr] = useState<string | null>(null);

  async function load(select?: string) {
    const { data, error } = await supabase.from("form_template").select("id,name,published,schema").order("name");
    setErr(errText(error));
    setTpls(data ?? []);
    if (select) setSel(select);
  }
  useEffect(() => { load(); }, []);

  const current = tpls?.find((t) => t.id === sel) ?? null;
  useEffect(() => {
    if (!sel && tpls?.length && !draft) setSel(tpls[0].id);
  }, [tpls, sel, draft]);
  useEffect(() => {
    if (current) setDraft({ id: current.id, name: current.name, published: current.published, rows: toRows(readSchema(current.schema).fields) });
  }, [current?.id]);

  function startNew() {
    setSel(null); setTab("design"); setErr(null);
    setDraft({ name: "", published: false, rows: toRows([{ key: "observaciones", label: "Observaciones", type: "textarea", required: false }]) });
  }

  async function save(publish?: boolean): Promise<void> {
    if (!draft) return;
    const body = { name: draft.name.trim(), schema: toSchema(draft.rows), published: publish ?? draft.published };
    const res = draft.id
      ? await supabase.from("form_template").update(body).eq("id", draft.id).select("id").single()
      : await supabase.from("form_template").insert({ ...body, company_id: me.company_id! }).select("id").single();
    if (res.error) return setErr(errText(res.error));
    setErr(null);
    setDraft({ ...draft, id: res.data.id, published: body.published });
    load(res.data.id);
  }

  return (
    <div className="page">
      <PageHead title="Formularios" sub="Lo que completa la gente en campo desde la app, con ubicación y hora.">
        {edit && <button className="btn primary" onClick={startNew}><Plus size={15} /> Nuevo formulario</button>}
      </PageHead>
      {err && <div className="inline-err" role="alert">{err}</div>}
      {!edit && me.role && <p className="ro-note"><Lock size={14} aria-hidden="true" /> Solo lectura: podés ver los formularios y sus envíos.</p>}

      {tpls && !tpls.length && !draft ? (
        <section className="card"><Empty icon={ClipboardList} title="Sin formularios">{edit ? "Creá uno con “Nuevo formulario”: armás los campos, lo publicás y aparece en la app." : "Todavía no hay formularios."}</Empty></section>
      ) : (
        <div className="fb">
          <nav className="card fb-list" aria-label="Formularios">
            <ul className="mw-list">
              {!draft?.id && draft && <li><button className="mw-row on"><b>{draft.name || "Formulario nuevo"}</b><span className="tag t-off">Sin guardar</span></button></li>}
              {(tpls ?? []).map((t) => (
                <li key={t.id}>
                  <button className={"mw-row" + (sel === t.id ? " on" : "")} aria-current={sel === t.id ? "true" : undefined} onClick={() => { setSel(t.id); setErr(null); }}>
                    <b>{t.name}</b>
                    <span className={"tag " + (t.published ? "t-online" : "t-off")}>{t.published ? "Publicado" : "Borrador"}</span>
                    <small>{readSchema(t.schema).fields.length} campos</small>
                  </button>
                </li>
              ))}
            </ul>
          </nav>
          {draft && (
            <div className="fb-work">
              <div className="filters">
                <div className="seg" role="tablist" aria-label="Sección">
                  <button role="tab" aria-selected={tab === "design"} className={tab === "design" ? "on" : ""} onClick={() => setTab("design")}>{edit ? "Diseño" : <><Eye size={13} /> Vista previa</>}</button>
                  <button role="tab" aria-selected={tab === "subs"} className={tab === "subs" ? "on" : ""} disabled={!draft.id} onClick={() => setTab("subs")}><Inbox size={13} /> Envíos</button>
                </div>
              </div>
              {tab === "subs" && draft.id ? <Submissions key={draft.id} tpl={{ id: draft.id, name: draft.name, published: draft.published, schema: current?.schema }} />
                : <Builder draft={draft} setDraft={setDraft} edit={edit} onSave={save} />}
            </div>
          )}
        </div>
      )}
    </div>
  );
}

function Builder({ draft, setDraft, edit, onSave }: { draft: Draft; setDraft: (d: Draft) => void; edit: boolean; onSave: (publish?: boolean) => Promise<void> }) {
  const [busy, setBusy] = useState(false);
  const schema = useMemo(() => toSchema(draft.rows), [draft.rows]);
  const errs = useMemo(() => [...(draft.name.trim() ? [] : ["Poné un nombre al formulario."]), ...validateSchema(schema)], [schema, draft.name]);
  const rows = draft.rows;
  const setRows = (r: Row[]) => setDraft({ ...draft, rows: r });
  const patch = (i: number, p: Partial<Row>) => setRows(rows.map((r, j) => (j === i ? { ...r, ...p } : r)));
  const move = (i: number, d: -1 | 1) => { const r = [...rows]; [r[i], r[i + d]] = [r[i + d], r[i]]; setRows(r); };
  const others = (i: number) => rows.filter((_, j) => j !== i).map((r) => r.key);

  async function run(publish?: boolean) {
    setBusy(true);
    await onSave(publish);
    setBusy(false);
  }

  const preview = (
    <section className="card preview" aria-label="Vista previa">
      <h2><Eye size={15} aria-hidden="true" /> Así lo ve la app</h2>
      <Preview name={draft.name} fields={schema.fields} />
    </section>
  );
  if (!edit) return preview;

  return (
    <div className="fb-grid">
      <section className="card" aria-label="Constructor">
        <div className="form">
          <label className="field"><span>Nombre del formulario</span><input value={draft.name} onChange={(e) => setDraft({ ...draft, name: e.target.value })} maxLength={80} placeholder="Ej.: Parte de ronda" /></label>
          <div className="flist">
            {rows.map((r, i) => (
              <div key={r.uid} className="frow">
                <div className="frow-top">
                  <span className="frow-n">{i + 1}</span>
                  <label className="field f-label"><span>Etiqueta</span>
                    <input value={r.label} maxLength={120} placeholder="Ej.: ¿Hubo novedades?"
                           onChange={(e) => patch(i, { label: e.target.value, ...(r.keyTouched ? {} : { key: slugKey(e.target.value, others(i)) }) })} />
                  </label>
                  <label className="field f-key"><span>Clave</span>
                    <input className="num" value={r.key} maxLength={40} spellCheck={false} aria-invalid={!/^[a-z0-9_]{1,40}$/.test(r.key) || others(i).includes(r.key)}
                           onChange={(e) => patch(i, { key: e.target.value, keyTouched: true })} />
                  </label>
                  <label className="field f-type"><span>Tipo</span>
                    <select value={r.type} onChange={(e) => patch(i, { type: e.target.value as FieldType })}>
                      {FIELD_TYPES.map((t) => <option key={t} value={t}>{TYPE_LABEL[t]}</option>)}
                    </select>
                  </label>
                  <div className="acts">
                    <button type="button" className="icon-btn" disabled={i === 0} onClick={() => move(i, -1)} aria-label={`Subir campo ${i + 1}`} title="Subir"><ArrowUp size={15} /></button>
                    <button type="button" className="icon-btn" disabled={i === rows.length - 1} onClick={() => move(i, 1)} aria-label={`Bajar campo ${i + 1}`} title="Bajar"><ArrowDown size={15} /></button>
                    <button type="button" className="icon-btn" onClick={() => setRows(rows.filter((_, j) => j !== i))} aria-label={`Quitar campo ${i + 1}`} title="Quitar"><Trash2 size={15} /></button>
                  </div>
                </div>
                {r.type === "select" && (
                  <label className="field"><span>Opciones <span className="hint">· una por línea</span></span>
                    <textarea value={r.optText} onChange={(e) => patch(i, { optText: e.target.value })} placeholder={"Sin novedades\nCon novedades"} rows={3} />
                  </label>
                )}
                <label className="chk"><input type="checkbox" checked={r.required} onChange={(e) => patch(i, { required: e.target.checked })} /> Obligatorio</label>
              </div>
            ))}
          </div>
          <button type="button" className="btn" disabled={rows.length >= MAX_FIELDS} style={{ justifySelf: "start" }}
                  onClick={() => setRows([...rows, { uid: ++uid, key: slugKey("campo", rows.map((r) => r.key)), label: "", type: "text", required: false, keyTouched: false, optText: "" }])}>
            <Plus size={15} /> Agregar campo <span className="num muted">{rows.length}/{MAX_FIELDS}</span>
          </button>
          {errs.length > 0 && <ul className="err-list" aria-live="polite">{errs.map((e) => <li key={e}>{e}</li>)}</ul>}
          <div className="actions">
            <button className="btn primary" disabled={busy || errs.length > 0} onClick={() => run()}>{busy ? "Guardando…" : draft.id ? "Guardar cambios" : "Guardar borrador"}</button>
            <button className="btn" disabled={busy || errs.length > 0} onClick={() => run(!draft.published)}>
              {draft.published ? "Despublicar" : "Guardar y publicar"}
            </button>
            {draft.published && <span className="hint">Publicado: los cambios llegan a la app al guardar.</span>}
          </div>
        </div>
      </section>
      {preview}
    </div>
  );
}

function Preview({ name, fields }: { name: string; fields: FormField[] }) {
  if (!fields.length) return <p className="hint">Agregá campos para verlos acá.</p>;
  return (
    <form className="form" onSubmit={(e) => e.preventDefault()} aria-label={`Vista previa de ${name || "formulario"}`}>
      {fields.map((f, i) => {
        const lab = <>{f.label || <span className="muted">Sin etiqueta</span>}{f.required && <span className="req" aria-label="obligatorio">*</span>}</>;
        if (f.type === "checkbox") return <label key={i} className="chk"><input type="checkbox" />{lab}</label>;
        return (
          <label key={i} className="field"><span>{lab}</span>
            {f.type === "textarea" ? <textarea /> : f.type === "select" ? (
              <select defaultValue=""><option value="" disabled>Elegí una opción</option>{(f.options ?? []).map((o) => <option key={o}>{o}</option>)}</select>
            ) : <input type={f.type === "number" ? "number" : f.type === "date" ? "date" : "text"} />}
          </label>
        );
      })}
    </form>
  );
}

type Sub = { id: string; ts: string; data: Record<string, unknown>; geom: unknown; asset: { person_name: string | null; alias: string | null } | null };
const LIMIT = 1000;

function Submissions({ tpl }: { tpl: Tpl }) {
  const [rows, setRows] = useState<Sub[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    supabase.from("form_submission").select("id,ts,data,geom,asset:asset_id(person_name,alias)").eq("template_id", tpl.id)
      .order("ts", { ascending: false }).limit(LIMIT)
      .then(({ data, error }) => { setErr(errText(error)); setRows((data ?? []) as unknown as Sub[]); });
  }, [tpl.id]);

  const fields = readSchema(tpl.schema).fields;
  // Columnas: las del formulario actual y, al final, claves de versiones anteriores que sigan en los envíos.
  const keys = useMemo(() => {
    const k = fields.map((f) => f.key);
    for (const r of rows ?? []) for (const x of Object.keys(r.data ?? {})) if (!k.includes(x)) k.push(x);
    return k;
  }, [rows, fields]);
  const label = (k: string) => fields.find((f) => f.key === k)?.label ?? k;
  const fmtTs = (ts: string) => new Date(ts).toLocaleString("es-AR", { hourCycle: "h23" });

  function exportCsv() {
    const body = (rows ?? []).map((r) => {
      const p = parsePoint(r.geom);
      return [fmtTs(r.ts), assetName(r.asset), ...keys.map((k) => r.data?.[k] ?? ""), p?.lat ?? "", p?.lon ?? ""];
    });
    downloadCsv(`formulario-${tpl.name.replace(/\W+/g, "_")}-${new Date().toISOString().slice(0, 10)}.csv`,
      toCsvTable([["fecha", "activo", ...keys, "lat", "lon"], ...body]));
  }

  return (
    <section className="card">
      <div className="actions" style={{ marginBottom: "var(--s3)" }}>
        <h2 style={{ margin: 0 }}>Envíos <span className="count">{rows?.length ?? "…"}</span></h2>
        <span className="sp" />
        <button className="btn" onClick={exportCsv} disabled={!rows?.length}><Download size={15} /> Exportar CSV</button>
      </div>
      {err && <div className="inline-err" role="alert">{err}</div>}
      {rows && rows.length >= LIMIT && <p className="hint">Se muestran los últimos {LIMIT}.</p>}
      {rows && !rows.length ? (
        <Empty icon={Inbox} title="Todavía no hay envíos">{tpl.published ? "Cuando alguien lo complete desde la app, aparece acá." : "Publicalo para que aparezca en la app."}</Empty>
      ) : (
        <div className="tbl-wrap">
          <table className="tbl">
            <thead><tr><th>Fecha</th><th>Activo</th>{keys.map((k) => <th key={k}>{label(k)}</th>)}<th>Ubicación</th><th>Comprobante</th></tr></thead>
            <tbody>
              {(rows ?? []).map((r) => {
                const p = parsePoint(r.geom);
                return (
                  <tr key={r.id}>
                    <td className="num" style={{ whiteSpace: "nowrap" }}>{fmtTs(r.ts)}</td>
                    <td>{assetName(r.asset)}</td>
                    {keys.map((k) => <td key={k}>{fmtVal(r.data?.[k])}</td>)}
                    <td>{p ? <a href={osmUrl(p)} target="_blank" rel="noreferrer" className="num">{p.lat.toFixed(5)}, {p.lon.toFixed(5)}</a> : <span className="muted">—</span>}</td>
                    <td><a href={href("comprobante", { id: r.id })}>Ver</a></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
