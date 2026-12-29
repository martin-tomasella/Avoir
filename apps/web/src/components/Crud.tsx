// Pantalla de alta/baja/modificación sobre una tabla (lista + editor lateral), con el
// mismo diseño que Jornadas. La usan Clientes, Carteras, Visitas, Productos, Pedidos y
// Oportunidades. La RLS decide qué se puede escribir; `edit` solo oculta botones.
import { useEffect, useMemo, useState, type ReactNode } from "react";
import { Plus, X, Trash2, Lock, Search, type LucideIcon } from "lucide-react";
import { supabase } from "../lib/supabase";
import { assetName } from "../lib/data";
import { errText, useMe } from "../lib/me";
import { Empty, PageHead } from "./ui";

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type Row = Record<string, any>;
export type RefKind = "asset" | "client" | "portfolio" | "control_point" | "product" | "form_template" | "group" | "geozone";
export type Refs = Record<RefKind, Map<string, string>>;
export type Field = {
  key: string;
  label: string;
  type: "text" | "textarea" | "number" | "select" | "date" | "datetime" | "ref" | "bool" | "color" | "time" | "multi";
  required?: boolean;
  options?: [string, string][];
  ref?: RefKind;
  placeholder?: string;
  pattern?: string;
};
export type Col = { label: string; render: (r: Row, refs: Refs) => ReactNode; num?: boolean; r?: boolean };

// ponytail: cliente sin tipos para tablas dinámicas; los tipos viven en cada pantalla.
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export const db = supabase as unknown as { from: (t: string) => any };

const REF_SRC: Record<RefKind, [string, string, (r: Row) => string]> = {
  asset: ["asset", "id,person_name,alias", (r) => assetName(r)],
  client: ["client", "id,name", (r) => r.name],
  portfolio: ["portfolio", "id,name", (r) => r.name],
  control_point: ["control_point", "id,name", (r) => r.name],
  product: ["product", "id,name", (r) => r.name],
  form_template: ["form_template", "id,name", (r) => r.name],
  group: ["group", "id,name", (r) => r.name],
  geozone: ["geozone", "id,name", (r) => r.name],
};

const EMPTY_REFS = (): Refs => ({ asset: new Map(), client: new Map(), portfolio: new Map(), control_point: new Map(), product: new Map(), form_template: new Map(), group: new Map(), geozone: new Map() });

/** Carga los nombres de las tablas referenciadas (id → nombre). */
export function useRefs(kinds: RefKind[]): Refs {
  const [refs, setRefs] = useState<Refs>(EMPTY_REFS);
  const key = kinds.join();
  useEffect(() => {
    Promise.all(kinds.map(async (k) => {
      const [t, cols, name] = REF_SRC[k];
      const { data } = await db.from(t).select(cols).limit(2000);
      return [k, new Map((data ?? []).map((r: Row) => [r.id as string, name(r)]))] as const;
    })).then((all) => setRefs((prev) => ({ ...prev, ...Object.fromEntries(all) })));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);
  return refs;
}

export const fmtDate = (v: string | null | undefined) =>
  v ? new Date(v.length === 10 ? v + "T12:00" : v).toLocaleDateString("es-AR") : "—";
export const fmtDateTime = (v: string | null | undefined) =>
  v ? new Date(v).toLocaleString("es-AR", { dateStyle: "short", timeStyle: "short" }) : "—";
export const money = (v: number | string | null | undefined) =>
  v == null || v === "" ? "—" : Number(v).toLocaleString("es-AR", { style: "currency", currency: "ARS" });

/** Valor de la DB → valor del input. */
function toInput(f: Field, v: unknown): string | boolean {
  if (f.type === "bool") return !!v;
  if (v == null) return "";
  if (f.type === "datetime") {
    const d = new Date(v as string);
    return new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
  }
  if (f.type === "time") return String(v).slice(0, 5);
  return String(v); // multi: "a,b"
}

/** Valor del input → valor para la DB. */
function fromInput(f: Field, v: string | boolean): unknown {
  if (f.type === "bool") return !!v;
  if (f.type === "multi") return v ? (v as string).split(",") : [];
  if (v === "") return null;
  if (f.type === "number") return Number(v);
  if (f.type === "datetime") return new Date(v as string).toISOString();
  return typeof v === "string" ? v.trim() : v;
}

export function Crud({
  table, title, sub, icon, fields, columns, order, defaults = {}, edit, newLabel, refs, extra, top, search, filter, rowFilter, empty,
}: {
  table: string;
  title: string;
  sub: string;
  icon: LucideIcon;
  fields: Field[];
  columns: Col[];
  order: [string, boolean];
  defaults?: Row;
  edit: boolean;
  newLabel: string;
  refs: Refs;
  extra?: (row: Row, reload: () => void) => ReactNode;
  top?: (rows: Row[]) => ReactNode;
  search?: (r: Row, refs: Refs) => string;
  filter?: ReactNode;
  rowFilter?: (r: Row) => boolean;
  empty: string;
}) {
  const me = useMe();
  const [rows, setRows] = useState<Row[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [draft, setDraft] = useState<Row | null>(null);
  const [q, setQ] = useState("");

  async function load() {
    const { data, error } = await db.from(table).select("*").order(order[0], { ascending: order[1] }).limit(2000);
    setErr(errText(error));
    setRows(data ?? []);
  }
  useEffect(() => { load(); /* eslint-disable-next-line react-hooks/exhaustive-deps */ }, [table]);

  const shown = useMemo(() => {
    const s = q.trim().toLowerCase();
    return (rows ?? []).filter((r) => (!rowFilter || rowFilter(r)) && (!s || !search || search(r, refs).toLowerCase().includes(s)));
  }, [rows, q, search, refs, rowFilter]);

  function open(r?: Row) {
    setErr(null);
    const base = r ?? defaults;
    setDraft({ id: r?.id, ...Object.fromEntries(fields.map((f) => [f.key, toInput(f, base[f.key])])) });
  }

  async function save(e: React.FormEvent) {
    e.preventDefault();
    if (!draft) return;
    const body = Object.fromEntries(fields.map((f) => [f.key, fromInput(f, draft[f.key])]));
    const res = draft.id
      ? await db.from(table).update(body).eq("id", draft.id).select("*").single()
      : await db.from(table).insert({ ...body, company_id: me.company_id }).select("*").single();
    if (res.error) return setErr(errText(res.error));
    await load();
    setDraft(extra ? { ...draft, id: res.data.id } : null); // con detalle (ítems) queda abierto para cargarlo
  }

  async function remove() {
    if (!draft?.id || !confirm(`¿Borrar este registro de ${title.toLowerCase()}? No se puede deshacer.`)) return;
    const { error } = await db.from(table).delete().eq("id", draft.id);
    if (error) return setErr(errText(error));
    setDraft(null);
    load();
  }

  const missing = draft && fields.some((f) => f.required && (draft[f.key] === "" || draft[f.key] == null));
  const Icon = icon;
  const saved = rows?.find((r) => r.id === draft?.id);

  return (
    <div className="page">
      <PageHead title={title} sub={sub}>
        {edit && <button className="btn primary" onClick={() => open()}><Plus size={15} /> {newLabel}</button>}
      </PageHead>
      {err && !draft && <div className="inline-err" role="alert">{err}</div>}
      {!edit && me.role && <p className="ro-note"><Lock size={14} aria-hidden="true" /> Solo lectura.</p>}
      {rows && top?.(rows)}
      {(search || filter) && (
        <div className="filters" role="group" aria-label="Filtros" style={{ marginBottom: 12 }}>
          {search && (
            <label className="search">
              <Search size={15} aria-hidden="true" />
              <input type="search" placeholder="Buscar" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Buscar" style={{ width: "100%" }} />
            </label>
          )}
          {filter}
        </div>
      )}
      <div className={draft ? "split" : ""}>
        <section className="card">
          {rows && !shown.length ? (
            <Empty icon={Icon} title={rows.length ? "Sin resultados" : `Sin ${title.toLowerCase()}`}>{rows.length ? "Probá con otra búsqueda o filtro." : empty}</Empty>
          ) : (
            <div className="tbl-wrap">
              <table className="tbl">
                <thead><tr>{columns.map((c) => <th key={c.label} className={c.r ? "r" : undefined}>{c.label}</th>)}</tr></thead>
                <tbody>
                  {shown.map((r) => (
                    <tr key={r.id} className={(draft?.id === r.id ? "sel " : "") + "pick-row"} onClick={() => open(r)}>
                      {columns.map((c) => <td key={c.label} className={[c.num && "num", c.r && "r"].filter(Boolean).join(" ") || undefined}>{c.render(r, refs)}</td>)}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        </section>
        {draft && (
          <aside className="card editor" aria-label={draft.id ? "Editar" : newLabel}>
            <header>
              <div><h2>{draft.id ? "Editar" : newLabel}</h2></div>
              <button className="icon-btn" onClick={() => setDraft(null)} aria-label="Cerrar editor"><X size={16} /></button>
            </header>
            <form className="form" onSubmit={save}>
              <fieldset disabled={!edit} style={{ border: 0, padding: 0, margin: 0, display: "contents" }}>
                {fields.map((f) => <FieldInput key={f.key} f={f} refs={refs} value={draft[f.key]} onChange={(v) => setDraft({ ...draft, [f.key]: v })} />)}
              </fieldset>
              {err && <div className="inline-err" role="alert">{err}</div>}
              {edit && (
                <div className="actions">
                  <button className="btn primary" disabled={!!missing}>{draft.id ? "Guardar cambios" : "Crear"}</button>
                  <button type="button" className="btn ghost" onClick={() => setDraft(null)}>Cerrar</button>
                  <span className="sp" />
                  {draft.id && <button type="button" className="icon-btn" onClick={remove} aria-label="Borrar" title="Borrar"><Trash2 size={16} /></button>}
                </div>
              )}
            </form>
            {saved && extra?.(saved, load)}
          </aside>
        )}
      </div>
    </div>
  );
}

function FieldInput({ f, value, onChange, refs }: { f: Field; value: unknown; onChange: (v: string | boolean) => void; refs: Refs }) {
  const label = <span>{f.label}{f.required && <span className="hint"> *</span>}</span>;
  const v = value as string;
  if (f.type === "bool")
    return <label className="chk"><input type="checkbox" checked={!!value} onChange={(e) => onChange(e.target.checked)} /> {f.label}</label>;
  if (f.type === "multi") {
    const on = v ? v.split(",") : [];
    return (
      <fieldset className="field" style={{ border: 0, padding: 0, margin: 0 }}><legend>{f.label}</legend>
        {(f.options ?? []).map(([k, l]) => (
          <label key={k} className="chk"><input type="checkbox" checked={on.includes(k)}
            onChange={(e) => onChange((e.target.checked ? [...on, k] : on.filter((x) => x !== k)).join())} /> {l}</label>))}
      </fieldset>
    );
  }
  if (f.type === "textarea")
    return <label className="field">{label}<textarea value={v} onChange={(e) => onChange(e.target.value)} rows={3} maxLength={2000} placeholder={f.placeholder} /></label>;
  if (f.type === "select" || f.type === "ref") {
    const opts = f.type === "select" ? f.options ?? [] : [...refs[f.ref!].entries()].sort((a, b) => a[1].localeCompare(b[1]));
    return (
      <label className="field">{label}
        <select value={v} onChange={(e) => onChange(e.target.value)} required={f.required}>
          {(!f.required || f.type === "ref") && <option value="">{f.required ? "Elegir…" : "—"}</option>}
          {opts.map(([k, l]) => <option key={k} value={k}>{l}</option>)}
        </select>
      </label>
    );
  }
  const type = f.type === "datetime" ? "datetime-local" : f.type === "number" ? "number" : f.type === "date" ? "date" : f.type === "color" || f.type === "time" ? f.type : "text";
  return (
    <label className="field">{label}
      <input type={type} step={f.type === "number" ? "any" : undefined} value={v} onChange={(e) => onChange(e.target.value)}
             required={f.required} maxLength={type === "text" ? 200 : undefined} placeholder={f.placeholder} pattern={f.pattern} title={f.pattern && f.placeholder ? `Ejemplo: ${f.placeholder}` : undefined} />
    </label>
  );
}

export function Tag({ text, tone }: { text: string; tone: "online" | "recent" | "offline" | "alarm" }) {
  return <span className={`tag t-${tone}`}>{text}</span>;
}
