import { useEffect, useMemo, useState } from "react";
import { Smartphone, Cpu, Truck, Plus, Search, X, Battery, BatteryLow, Satellite, Users2, Trash2, Lock } from "lucide-react";
import { supabase } from "../lib/supabase";
import { useFleet } from "../lib/fleet";
import { fetchDevices, assetName, type Device } from "../lib/data";
import { canConfig, errText, useMe } from "../lib/me";
import { ago, maskId } from "../lib/telemetry";
import { href } from "../lib/route";
import { Empty, PageHead, StateTag } from "../components/ui";

type Asset = { id: string; alias: string | null; person_name: string | null; cargo: string | null; phone: string | null; group_id: string | null; active: boolean };
type Group = { id: string; name: string };
type Draft = Omit<Asset, "id"> & { id?: string };
const BLANK: Draft = { alias: "", person_name: "", cargo: "", phone: "", group_id: null, active: true };

export default function AssetsScreen() {
  const { assets: fleet, reload: reloadFleet } = useFleet();
  const me = useMe();
  const edit = canConfig(me.role);
  const [tab, setTab] = useState<"assets" | "groups">("assets");
  const [rows, setRows] = useState<Asset[] | null>(null);
  const [groups, setGroups] = useState<Group[]>([]);
  const [devices, setDevices] = useState<Device[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [q, setQ] = useState("");
  const [show, setShow] = useState<"on" | "off" | "all">("on");
  const [draft, setDraft] = useState<Draft | null>(null);

  async function load() {
    const [a, g, d] = await Promise.all([
      supabase.from("asset").select("id,alias,person_name,cargo,phone,group_id,active").order("person_name"),
      supabase.from("group").select("id,name").order("name"),
      fetchDevices().catch(() => [] as Device[]),
    ]);
    setErr(errText(a.error ?? g.error));
    setRows(a.data ?? []);
    setGroups(g.data ?? []);
    setDevices(d);
  }
  useEffect(() => { load(); }, []);

  const live = useMemo(() => new Map(fleet.map((f) => [f.asset_id, f])), [fleet]);
  const devOf = useMemo(() => new Map(devices.filter((d) => d.asset_id).map((d) => [d.asset_id!, d])), [devices]);
  const gName = useMemo(() => new Map(groups.map((g) => [g.id, g.name])), [groups]);
  const list = (rows ?? []).filter((a) =>
    (show === "all" || a.active === (show === "on")) &&
    (!q || `${assetName(a)} ${a.alias ?? ""} ${a.cargo ?? ""} ${gName.get(a.group_id ?? "") ?? ""}`.toLowerCase().includes(q.toLowerCase())));
  const nOff = (rows ?? []).filter((a) => !a.active).length;

  async function save(d: Draft) {
    const body = {
      alias: d.alias?.trim() || null, person_name: d.person_name?.trim() || null, cargo: d.cargo?.trim() || null,
      phone: d.phone?.trim() || null, group_id: d.group_id || null, active: d.active,
    };
    const { error } = d.id
      ? await supabase.from("asset").update(body).eq("id", d.id)
      : await supabase.from("asset").insert({ ...body, company_id: me.company_id! });
    if (error) return errText(error);
    setDraft(null);
    load();
    reloadFleet();
    return null;
  }

  return (
    <div className="page">
      <PageHead title="Activos" sub={rows ? `${rows.length - nOff} activos${nOff ? ` · ${nOff} inactivos` : ""} · personas, vehículos y trackers` : "Cargando…"}>
        <div className="seg" role="tablist" aria-label="Sección">
          <button role="tab" aria-selected={tab === "assets"} className={tab === "assets" ? "on" : ""} onClick={() => setTab("assets")}><Truck size={13} /> Activos</button>
          <button role="tab" aria-selected={tab === "groups"} className={tab === "groups" ? "on" : ""} onClick={() => setTab("groups")}><Users2 size={13} /> Grupos <span className="n">{groups.length}</span></button>
        </div>
        {edit && tab === "assets" && <button className="btn primary" onClick={() => setDraft({ ...BLANK })}><Plus size={15} /> Nuevo activo</button>}
      </PageHead>
      {err && <div className="inline-err" role="alert">{err}</div>}
      {!edit && me.role && <p className="ro-note"><Lock size={14} aria-hidden="true" /> Solo lectura: las altas y cambios los hacen administradores.</p>}

      {tab === "groups" ? <Groups groups={groups} assets={rows ?? []} edit={edit} companyId={me.company_id} onChange={() => { load(); reloadFleet(); }} /> : (
        <div className={draft ? "split" : ""}>
          <section className="card">
            <div className="filters" style={{ marginBottom: "var(--s3)" }}>
              <label className="search">
                <Search size={15} aria-hidden="true" />
                <input type="search" placeholder="Buscar nombre, alias, cargo o grupo" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Buscar activo" />
              </label>
              <div className="seg" role="group" aria-label="Mostrar">
                {([["on", "Activos"], ["off", "Inactivos"], ["all", "Todos"]] as const).map(([k, l]) => (
                  <button key={k} className={show === k ? "on" : ""} aria-pressed={show === k} onClick={() => setShow(k)}>{l}</button>
                ))}
              </div>
            </div>
            {rows && !list.length ? (
              <Empty icon={Truck} title={rows.length ? "Ningún activo coincide" : "Todavía no hay activos"}>
                {rows.length ? "Probá con otro texto o mostrando también los inactivos." : edit ? "Creá el primero con “Nuevo activo”. Cuando alguien inicie sesión en la app, su teléfono queda vinculado solo." : "Un administrador tiene que darlos de alta."}
              </Empty>
            ) : (
              <div className="tbl-wrap">
                <table className="tbl">
                  <thead><tr><th>Activo</th><th>Grupo</th><th>Teléfono</th><th>Dispositivo</th><th>Último reporte</th><th>Estado</th></tr></thead>
                  <tbody>
                    {list.map((a) => {
                      const d = devOf.get(a.id);
                      const f = live.get(a.id);
                      const st = d?.status ?? {};
                      return (
                        <tr key={a.id} className={(draft?.id === a.id ? "sel " : "") + (a.active ? "" : "dim ") + (edit ? "pick-row" : "")} onClick={edit ? () => setDraft({ ...a }) : undefined}>
                          <td>
                            {edit ? <button className="rowbtn" onClick={(e) => { e.stopPropagation(); setDraft({ ...a }); }} aria-label={`Editar ${assetName(a)}`}><b>{assetName(a)}</b></button>
                              : <a href={href("mapa", { asset: a.id })}><b>{assetName(a)}</b></a>}
                            <div className="small muted">{[a.person_name && a.alias && a.alias !== a.person_name ? a.alias : null, a.cargo].filter(Boolean).join(" · ") || "—"}</div>
                          </td>
                          <td>{gName.get(a.group_id ?? "") ?? <span className="muted">—</span>}</td>
                          <td className="num">{a.phone || <span className="muted">—</span>}</td>
                          <td>{d ? (
                            <span className="dev">
                              {d.kind === "app" ? <Smartphone size={13} aria-hidden="true" /> : <Cpu size={13} aria-hidden="true" />}
                              {d.kind === "app" ? "App" : "Tracker"} <span className="num muted">{maskId(d.identifier)}</span>
                            </span>
                          ) : <span className="muted">Sin dispositivo</span>}</td>
                          <td>
                            <span className="num">{ago(f?.lastSeen ?? d?.last_report_at)}</span>
                            <span className="bits" style={{ marginLeft: 8 }}>
                              {typeof st.battery === "number" && <span className={"bit" + (st.battery < 20 ? " low" : "")} title={`Batería ${st.battery}%`}>{st.battery < 20 ? <BatteryLow size={13} aria-hidden="true" /> : <Battery size={13} aria-hidden="true" />}{Math.round(st.battery)}%</span>}
                              {typeof st.gps === "boolean" && <span className={"bit" + (st.gps ? "" : " low")} title={st.gps ? "GPS encendido" : "GPS apagado"}><Satellite size={13} aria-hidden="true" />{st.gps ? "GPS" : "Sin GPS"}</span>}
                            </span>
                          </td>
                          <td>{!a.active ? <span className="tag t-off">Inactivo</span> : f ? <StateTag state={f.state} /> : <StateTag state="offline" />}</td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </section>
          {draft && <AssetEditor key={draft.id ?? "new"} draft={draft} groups={groups} device={draft.id ? devOf.get(draft.id) : undefined} onSave={save} onClose={() => setDraft(null)} />}
        </div>
      )}
    </div>
  );
}

function AssetEditor({ draft, groups, device, onSave, onClose }: {
  draft: Draft; groups: Group[]; device?: Device; onSave: (d: Draft) => Promise<string | null>; onClose: () => void;
}) {
  const [d, setD] = useState(draft);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const set = (k: keyof Draft) => (e: React.ChangeEvent<HTMLInputElement | HTMLSelectElement>) => setD({ ...d, [k]: e.target.value });
  const named = !!(d.person_name?.trim() || d.alias?.trim());

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setErr(await onSave(d));
    setBusy(false);
  }

  return (
    <aside className="card editor" aria-label={d.id ? "Editar activo" : "Nuevo activo"}>
      <header>
        <div><h2>{d.id ? assetName(draft) : "Nuevo activo"}</h2><p>{d.id ? "Datos que ven los operadores en el mapa." : "Una persona, un vehículo o un objeto a seguir."}</p></div>
        <button className="icon-btn" onClick={onClose} aria-label="Cerrar editor"><X size={16} /></button>
      </header>
      <form className="form" onSubmit={submit}>
        <label className="field"><span>Persona</span><input value={d.person_name ?? ""} onChange={set("person_name")} maxLength={120} placeholder="Nombre y apellido" autoFocus /></label>
        <label className="field"><span>Alias <span className="hint">· para vehículos u objetos, o un apodo</span></span><input value={d.alias ?? ""} onChange={set("alias")} maxLength={80} placeholder="Ej.: Móvil 12" /></label>
        <div className="two">
          <label className="field"><span>Cargo</span><input value={d.cargo ?? ""} onChange={set("cargo")} maxLength={80} placeholder="Ej.: Vigilador" /></label>
          <label className="field"><span>Teléfono</span><input type="tel" value={d.phone ?? ""} onChange={set("phone")} maxLength={40} placeholder="+54 9 11 …" /></label>
        </div>
        <label className="field"><span>Grupo</span>
          <select value={d.group_id ?? ""} onChange={set("group_id")}>
            <option value="">Sin grupo</option>
            {groups.map((g) => <option key={g.id} value={g.id}>{g.name}</option>)}
          </select>
        </label>
        <label className="chk"><input type="checkbox" checked={d.active} onChange={(e) => setD({ ...d, active: e.target.checked })} /> Activo <span className="hint">· los inactivos no aparecen en el mapa</span></label>
        {d.id && (
          <dl className="kv">
            <div><dt>Dispositivo</dt><dd>{device ? <span className="dev">{device.kind === "app" ? <Smartphone size={13} aria-hidden="true" /> : <Cpu size={13} aria-hidden="true" />}{device.kind === "app" ? "App" : "Tracker"}{device.model ? ` · ${device.model}` : ""}</span> : "Sin dispositivo vinculado"}</dd></div>
            {device && <div><dt>Identificador</dt><dd className="num">{maskId(device.identifier)}</dd></div>}
            {device && <div><dt>Último reporte</dt><dd>{ago(device.last_report_at)}</dd></div>}
          </dl>
        )}
        {!named && <p className="field-err">Completá la persona o el alias.</p>}
        {err && <div className="inline-err" role="alert">{err}</div>}
        <div className="actions">
          <button className="btn primary" type="submit" disabled={busy || !named}>{busy ? "Guardando…" : d.id ? "Guardar cambios" : "Crear activo"}</button>
          <button className="btn ghost" type="button" onClick={onClose}>Cancelar</button>
        </div>
      </form>
    </aside>
  );
}

function Groups({ groups, assets, edit, companyId, onChange }: {
  groups: Group[]; assets: Asset[]; edit: boolean; companyId: string | null; onChange: () => void;
}) {
  const [name, setName] = useState("");
  const [renaming, setRenaming] = useState<Group | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const count = (id: string) => assets.filter((a) => a.group_id === id).length;

  async function run(p: PromiseLike<{ error: { message: string; code?: string } | null }>) {
    const { error } = await p;
    setErr(errText(error));
    if (!error) onChange();
    return !error;
  }
  async function add(e: React.FormEvent) {
    e.preventDefault();
    if (name.trim() && await run(supabase.from("group").insert({ name: name.trim(), company_id: companyId! }))) setName("");
  }
  async function rename(e: React.FormEvent) {
    e.preventDefault();
    if (renaming?.name.trim() && await run(supabase.from("group").update({ name: renaming.name.trim() }).eq("id", renaming.id))) setRenaming(null);
  }
  function del(g: Group) {
    const n = count(g.id);
    if (confirm(`¿Borrar el grupo “${g.name}”?${n ? ` Sus ${n} activos quedan sin grupo.` : ""}`)) run(supabase.from("group").delete().eq("id", g.id));
  }

  return (
    <section className="card" style={{ maxWidth: 720 }}>
      <h2>Grupos</h2>
      <p className="muted" style={{ fontSize: "var(--t-sm)", marginBottom: "var(--s3)" }}>Ordenan la lista del mapa y los filtros (por cuadrilla, cliente o zona).</p>
      {edit && (
        <form className="actions" onSubmit={add} style={{ marginBottom: "var(--s3)" }}>
          <input value={name} onChange={(e) => setName(e.target.value)} placeholder="Nombre del grupo nuevo" maxLength={80} aria-label="Nombre del grupo nuevo" style={{ flex: 1 }} />
          <button className="btn primary" disabled={!name.trim()}><Plus size={15} /> Agregar grupo</button>
        </form>
      )}
      {err && <div className="inline-err" role="alert">{err}</div>}
      {!groups.length ? <Empty icon={Users2} title="Sin grupos">{edit ? "Creá uno arriba y asignalo desde la ficha de cada activo." : "Todavía no se crearon grupos."}</Empty> : (
        <div className="tbl-wrap">
          <table className="tbl">
            <thead><tr><th>Grupo</th><th className="r">Activos</th>{edit && <th className="acts"><span className="sr">Acciones</span></th>}</tr></thead>
            <tbody>
              {groups.map((g) => (
                <tr key={g.id}>
                  <td>{renaming?.id === g.id ? (
                    <form className="actions" onSubmit={rename}>
                      <input value={renaming.name} onChange={(e) => setRenaming({ ...renaming, name: e.target.value })} maxLength={80} aria-label="Nuevo nombre" autoFocus />
                      <button className="btn sm primary">Guardar</button>
                      <button className="btn sm ghost" type="button" onClick={() => setRenaming(null)}>Cancelar</button>
                    </form>
                  ) : <b>{g.name}</b>}</td>
                  <td className="r num">{count(g.id)}</td>
                  {edit && <td className="acts">
                    <button className="btn sm ghost" onClick={() => setRenaming({ ...g })}>Renombrar</button>
                    <button className="icon-btn" onClick={() => del(g)} aria-label={`Borrar grupo ${g.name}`} title="Borrar grupo"><Trash2 size={15} /></button>
                  </td>}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
