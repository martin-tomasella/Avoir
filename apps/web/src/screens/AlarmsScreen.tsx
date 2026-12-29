import { useEffect, useState } from "react";
import { Siren, Gauge, Hexagon, BellRing, MapPin, Check, ShieldCheck } from "lucide-react";
import { supabase } from "../lib/supabase";
import { ALARM_LABEL, URGENT_ALARMS as URGENT, assetName } from "../lib/data";
import { ago } from "../lib/telemetry";
import { errText, useMe } from "../lib/me";
import { href } from "../lib/route";
import { Empty, PageHead } from "../components/ui";

type AlarmRow = {
  id: string;
  type: string;
  status: string;
  description: string | null;
  event_ts: string;
  last_event_ts: string | null;
  closed_at: string | null;
  hits: number;
  assigned_at: string | null;
  resolution: string | null;
  asset_id: string | null;
  asset: { person_name: string | null; alias: string | null } | null;
};

const SELECT = "id,type,status,description,event_ts,last_event_ts,closed_at,hits,assigned_at,resolution,asset_id,asset:asset_id(person_name,alias)";
const ICON: Record<string, typeof Siren> = { panic: Siren, overspeed: Gauge, geozone: Hexagon };

export default function AlarmsScreen() {
  const me = useMe();
  const [rows, setRows] = useState<AlarmRow[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [, tick] = useState(0);

  function load() {
    supabase.from("alarm").select(SELECT).order("event_ts", { ascending: false }).limit(150)
      .then(({ data, error }) => {
        if (error) setErr(error.message);
        setRows((data ?? []) as unknown as AlarmRow[]);
      });
  }

  // Inserta o reemplaza una fila (trae el join con asset, que el payload de Realtime no incluye)
  async function upsertRow(id: string) {
    const { data } = await supabase.from("alarm").select(SELECT).eq("id", id).maybeSingle();
    if (!data) return;
    const row = data as unknown as AlarmRow;
    setRows((prev) => (prev ?? []).some((r) => r.id === id) ? prev!.map((r) => (r.id === id ? row : r)) : [row, ...(prev ?? [])]);
  }

  useEffect(() => {
    load();
    const ch = supabase
      .channel("alarms")
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "alarm" }, (p) => upsertRow(p.new.id))
      .on("postgres_changes", { event: "UPDATE", schema: "public", table: "alarm" }, (p) => upsertRow(p.new.id))
      // SUBSCRIBED se repite tras cada reconexión: recargar para no perder lo ocurrido mientras tanto
      .subscribe((status) => { if (status === "SUBSCRIBED") load(); });
    const t = setInterval(() => tick((n) => n + 1), 30_000); // refresca los "hace X"
    return () => { supabase.removeChannel(ch); clearInterval(t); };
  }, []);

  async function update(id: string, patch: Record<string, unknown>) {
    setErr(null);
    const { data, error } = await supabase.from("alarm").update(patch as never).eq("id", id).select("id");
    if (error || !data?.length) setErr(`No se pudo actualizar la alarma: ${errText(error) ?? "no tenés permiso para esta acción."}`);
    else upsertRow(id);
  }
  const ack = (id: string) => update(id, { status: "attention", operator_id: me.id, assigned_at: new Date().toISOString() });
  const close = (id: string, note: string) => update(id, { status: "closed", closed_at: new Date().toISOString(), operator_id: me.id, resolution: note.trim() || null });

  const open = (rows ?? []).filter((r) => r.status !== "closed")
    .sort((a, b) => Number(URGENT.includes(b.type)) - Number(URGENT.includes(a.type)) || b.event_ts.localeCompare(a.event_ts));
  const closed = (rows ?? []).filter((r) => r.status === "closed").slice(0, 50);

  return (
    <div className="page narrow">
      <PageHead title="Alarmas" sub={rows ? `${open.length} abiertas · lo urgente queda arriba de todo` : "Cargando…"} />
      {err && <div className="inline-err" role="alert">{err}</div>}

      <section aria-labelledby="h-open">
        <h2 id="h-open" className="sec-t">Abiertas <span className="count">{open.length}</span></h2>
        {rows && !open.length && <Empty icon={ShieldCheck} title="Sin alarmas abiertas">Cuando alguien presione pánico o se dispare una regla, aparece acá y suena un aviso.</Empty>}
        <ul className="feed">
          {open.map((r) => <AlarmItem key={r.id} r={r} onAck={() => ack(r.id)} onClose={(n) => close(r.id, n)} />)}
        </ul>
      </section>

      {closed.length > 0 && (
        <section aria-labelledby="h-closed">
          <h2 id="h-closed" className="sec-t">Cerradas recientemente</h2>
          <ul className="feed">
            {closed.map((r) => <AlarmItem key={r.id} r={r} />)}
          </ul>
        </section>
      )}
    </div>
  );
}

function AlarmItem({ r, onAck, onClose }: { r: AlarmRow; onAck?: () => void; onClose?: (note: string) => void }) {
  const [closing, setClosing] = useState(false);
  const [note, setNote] = useState("");
  const Icon = ICON[r.type] ?? BellRing;
  const panic = URGENT.includes(r.type) && r.status !== "closed";
  const last = r.last_event_ts ?? r.event_ts;
  return (
    <li className={"alarm" + (panic ? " panic" : "") + (r.status === "closed" ? " done" : "")}>
      <span className="alarm-ic"><Icon size={18} aria-hidden="true" /></span>
      <div className="alarm-body">
        <div className="alarm-l1">
          <b>{ALARM_LABEL[r.type] ?? r.type}</b>
          {r.hits > 1 && <span className="hits" title="Veces que se repitió mientras estaba abierta">×{r.hits}</span>}
          <span className="who">{assetName(r.asset)}</span>
        </div>
        {r.description && r.description !== ALARM_LABEL[r.type] && <p>{r.description}</p>}
        <div className="alarm-l3">
          <time dateTime={r.event_ts} title={new Date(r.event_ts).toLocaleString("es-AR", { hourCycle: "h23" })}>{ago(r.event_ts)}</time>
          {r.hits > 1 && <span>· última {ago(last)}</span>}
          {r.assigned_at && <span>· reconocida {ago(r.assigned_at)}</span>}
          {r.closed_at && <span>· cerrada {ago(r.closed_at)}</span>}
        </div>
        {r.resolution && <p className="hint">Cierre: {r.resolution}</p>}
        {closing && onClose && (
          <form className="toolbar" style={{ marginTop: 8 }} onSubmit={(e) => { e.preventDefault(); onClose(note); }}>
            <label className="field" style={{ flex: 1, minWidth: 200 }}>Qué pasó
              <input autoFocus value={note} maxLength={1000} onChange={(e) => setNote(e.target.value)} placeholder="Se lo llamó: está bien" /></label>
            <button className="btn sm primary"><Check size={14} /> Cerrar alarma</button>
            <button type="button" className="btn sm ghost" onClick={() => setClosing(false)}>Cancelar</button>
          </form>
        )}
      </div>
      <div className="alarm-act">
        {r.asset_id && <a className="btn sm" href={href("mapa", { asset: r.asset_id })}><MapPin size={14} /> Ver en mapa</a>}
        {onAck && !r.assigned_at && <button className={"btn sm" + (panic ? " danger" : "")} onClick={onAck}><ShieldCheck size={14} /> Reconocer</button>}
        {onClose && !closing && <button className="btn sm" onClick={() => setClosing(true)}><Check size={14} /> Cerrar</button>}
      </div>
    </li>
  );
}
