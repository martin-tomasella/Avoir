// Reportes por rango de fechas (y persona): fichaje, visitas, tareas, alarmas, formularios,
// cortes de ubicación y paradas/distancia. Todos se exportan a CSV.
import { useState } from "react";
import { BarChart3, Download, Play } from "lucide-react";
import { supabase } from "../lib/supabase";
import { errText } from "../lib/me";
import { downloadCsv, toCsvTable } from "../lib/csv";
import { Empty, PageHead } from "../components/ui";
import { db, useRefs, type Refs, type Row } from "../components/Crud";

type Table = { head: string[]; rows: (string | number)[][] };
type Ctx = { from: string; to: string; asset: string; refs: Refs };

const dt = (t?: string | null) => (t ? new Date(t).toLocaleString("es-AR", { dateStyle: "short", timeStyle: "short" }) : "");
const d = (t: string) => new Date(t).toLocaleDateString("es-AR");
const hm = (t?: string) => (t ? new Date(t).toLocaleTimeString("es-AR", { hour: "2-digit", minute: "2-digit" }) : "");
const name = (refs: Refs, id?: string | null) => (id ? refs.asset.get(id) ?? "—" : "—");

function haversine(a: Row, b: Row) {
  const R = 6371000, r = Math.PI / 180;
  const h = Math.sin(((b.lat - a.lat) * r) / 2) ** 2 + Math.cos(a.lat * r) * Math.cos(b.lat * r) * Math.sin(((b.lon - a.lon) * r) / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
const scoped = (q: any, c: Ctx, col = "asset_id") => (c.asset ? q.eq(col, c.asset) : q);

const REPORTS: { k: string; label: string; needsAsset?: boolean; run: (c: Ctx) => Promise<Table> }[] = [
  {
    k: "fichaje", label: "Fichaje (entrada, salida y pausas)",
    run: async (c) => {
      const { data, error } = await scoped(db.from("event").select("asset_id,type,ts").in("type", ["shift_start", "shift_end", "pause_start", "pause_end"])
        .gte("ts", c.from).lt("ts", c.to).order("ts"), c);
      if (error) throw error;
      const m = new Map<string, { in?: string; out?: string; pause: number; pf?: string }>();
      for (const e of (data ?? []) as Row[]) {
        const k = `${e.asset_id}|${d(e.ts)}`, s = m.get(k) ?? { pause: 0 };
        if (e.type === "shift_start" && !s.in) s.in = e.ts;
        if (e.type === "shift_end") s.out = e.ts;
        if (e.type === "pause_start") s.pf = e.ts;
        if (e.type === "pause_end" && s.pf) { s.pause += (+new Date(e.ts) - +new Date(s.pf)) / 60000; s.pf = undefined; }
        m.set(k, s);
      }
      return {
        head: ["Persona", "Día", "Entrada", "Salida", "Pausas (min)", "Horas netas"],
        rows: [...m.entries()].map(([k, s]) => {
          const [a, day] = k.split("|");
          const net = s.in && s.out ? ((+new Date(s.out) - +new Date(s.in)) / 60000 - s.pause) / 60 : null;
          return [name(c.refs, a), day, hm(s.in), hm(s.out), Math.round(s.pause), net == null ? "" : net.toFixed(2)];
        }),
      };
    },
  },
  {
    k: "visitas", label: "Visitas",
    run: async (c) => {
      const { data, error } = await scoped(db.from("visit").select("*").gte("scheduled_at", c.from).lt("scheduled_at", c.to).order("scheduled_at"), c);
      if (error) throw error;
      const st: Record<string, string> = { scheduled: "Programada", in_progress: "En curso", done: "Realizada", missed: "No realizada", cancelled: "Cancelada" };
      return {
        head: ["Programada", "Cliente", "Persona", "Estado", "Llegada", "Salida", "Minutos en el cliente", "Notas"],
        rows: ((data ?? []) as Row[]).map((v) => [dt(v.scheduled_at), c.refs.client.get(v.client_id) ?? "—", name(c.refs, v.asset_id), st[v.status] ?? v.status,
          dt(v.checkin_at), dt(v.checkout_at), v.checkin_at && v.checkout_at ? Math.round((+new Date(v.checkout_at) - +new Date(v.checkin_at)) / 60000) : "", v.notes ?? ""]),
      };
    },
  },
  {
    k: "tareas", label: "Tareas",
    run: async (c) => {
      const { data, error } = await scoped(db.from("task").select("*").gte("created_at", c.from).lt("created_at", c.to).order("created_at"), c);
      if (error) throw error;
      return {
        head: ["Creada", "Tarea", "Tipo", "Persona", "Estado", "Inicio", "Fin", "Observaciones"],
        rows: ((data ?? []) as Row[]).map((t) => [dt(t.created_at), t.title ?? "", t.type ?? "", name(c.refs, t.asset_id), t.status, dt(t.started_at), dt(t.finished_at), t.notes ?? ""]),
      };
    },
  },
  {
    k: "alarmas", label: "Alarmas",
    run: async (c) => {
      const { data, error } = await scoped(db.from("alarm").select("*").gte("event_ts", c.from).lt("event_ts", c.to).order("event_ts"), c);
      if (error) throw error;
      return {
        head: ["Fecha", "Tipo", "Persona", "Estado", "Repeticiones", "Cerrada", "Descripción"],
        rows: ((data ?? []) as Row[]).map((a) => [dt(a.event_ts), a.type, name(c.refs, a.asset_id), a.status, a.hits ?? 1, dt(a.closed_at), a.description ?? ""]),
      };
    },
  },
  {
    k: "formularios", label: "Formularios enviados",
    run: async (c) => {
      const [{ data, error }, t] = await Promise.all([
        scoped(db.from("form_submission").select("template_id,asset_id,ts,data").gte("ts", c.from).lt("ts", c.to).order("ts"), c),
        db.from("form_template").select("id,name"),
      ]);
      if (error) throw error;
      const tn = new Map(((t.data ?? []) as Row[]).map((x) => [x.id, x.name]));
      return {
        head: ["Fecha", "Formulario", "Persona", "Respuestas"],
        rows: ((data ?? []) as Row[]).map((f) => [dt(f.ts), tn.get(f.template_id) ?? "—", name(c.refs, f.asset_id), JSON.stringify(f.data)]),
      };
    },
  },
  {
    k: "cortes", label: "Cortes de ubicación en horario",
    run: async (c) => {
      const { data, error } = await scoped(db.from("event").select("asset_id,type,ts,payload").in("type", ["tracking_off", "tracking_on"])
        .gte("ts", c.from).lt("ts", c.to).order("ts"), c);
      if (error) throw error;
      const why: Record<string, string> = { no_permission: "Sin permiso", gps_error: "GPS apagado o sin señal", logout: "Cerró sesión", service_stopped: "App detenida" };
      return {
        head: ["Fecha", "Persona", "Evento", "Motivo"],
        rows: ((data ?? []) as Row[]).filter((e) => e.payload?.reason !== "schedule")
          .map((e) => [dt(e.ts), name(c.refs, e.asset_id), e.type === "tracking_off" ? "Se detuvo" : "Se reanudó", why[e.payload?.reason] ?? e.payload?.reason ?? ""]),
      };
    },
  },
  {
    k: "paradas", label: "Paradas y distancia (una persona)", needsAsset: true,
    run: async (c) => {
      const { data, error } = await supabase.rpc("asset_track", { p_asset: c.asset, p_from: c.from, p_to: c.to });
      if (error) throw error;
      const pts = (data ?? []) as Row[];
      let km = 0;
      const rows: (string | number)[][] = [];
      for (let i = 1; i < pts.length; i++) {
        km += haversine(pts[i - 1], pts[i]) / 1000;
        const gap = (+new Date(pts[i].ts) - +new Date(pts[i - 1].ts)) / 60000;
        // ponytail: parada = 5+ min sin un punto nuevo (la app solo registra al moverse 6 m).
        if (gap >= 5) rows.push([dt(pts[i - 1].ts), dt(pts[i].ts), Math.round(gap), `${pts[i - 1].lat.toFixed(5)}, ${pts[i - 1].lon.toFixed(5)}`]);
      }
      rows.push(["", "", "", `Distancia total: ${km.toFixed(1)} km · ${pts.length} puntos`]);
      return { head: ["Desde", "Hasta", "Minutos detenido", "Ubicación"], rows };
    },
  },
];

const iso = (day: string, end = false) => new Date(new Date(day + "T00:00").getTime() + (end ? 864e5 : 0)).toISOString();
const todayStr = () => new Date(Date.now() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 10);

export default function ReportsScreen() {
  const refs = useRefs(["asset", "client"]);
  const [k, setK] = useState(REPORTS[0].k);
  const [from, setFrom] = useState(todayStr());
  const [to, setTo] = useState(todayStr());
  const [asset, setAsset] = useState("");
  const [out, setOut] = useState<Table | null>(null);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const rep = REPORTS.find((r) => r.k === k)!;

  async function run() {
    if (rep.needsAsset && !asset) return setErr("Este reporte es por persona: elegí una.");
    setBusy(true); setErr(null);
    try {
      setOut(await rep.run({ from: iso(from), to: iso(to, true), asset, refs }));
    } catch (e) {
      setErr(errText(e as { message: string }) ?? "No se pudo generar el reporte.");
    }
    setBusy(false);
  }

  return (
    <div className="page">
      <PageHead title="Reportes" sub="Consultá por rango de fechas y exportá a CSV (Excel).">
        {out && out.rows.length > 0 && (
          <button className="btn" onClick={() => downloadCsv(`avoir-${k}-${from}_${to}.csv`, toCsvTable([out.head, ...out.rows]))}>
            <Download size={15} /> Exportar CSV
          </button>
        )}
      </PageHead>
      <div className="toolbar" role="group" aria-label="Consulta" style={{ marginBottom: 16 }}>
        <label className="field"><span>Reporte</span>
          <select value={k} onChange={(e) => { setK(e.target.value); setOut(null); }}>
            {REPORTS.map((r) => <option key={r.k} value={r.k}>{r.label}</option>)}
          </select>
        </label>
        <label className="field"><span>Desde</span><input type="date" value={from} max={to} onChange={(e) => setFrom(e.target.value)} /></label>
        <label className="field"><span>Hasta</span><input type="date" value={to} min={from} onChange={(e) => setTo(e.target.value)} /></label>
        <label className="field"><span>Persona</span>
          <select value={asset} onChange={(e) => setAsset(e.target.value)}>
            <option value="">{rep.needsAsset ? "Elegir…" : "Todas"}</option>
            {[...refs.asset.entries()].sort((a, b) => a[1].localeCompare(b[1])).map(([id, n]) => <option key={id} value={id}>{n}</option>)}
          </select>
        </label>
        <button className="btn primary" onClick={run} disabled={busy}><Play size={14} /> {busy ? "Generando…" : "Generar"}</button>
      </div>
      {err && <div className="inline-err" role="alert">{err}</div>}
      <section className="card">
        {!out ? <Empty icon={BarChart3} title="Elegí un reporte y tocá Generar" /> : !out.rows.length ? <Empty icon={BarChart3} title="Sin datos en ese período" /> : (
          <div className="tbl-wrap">
            <table className="tbl">
              <thead><tr>{out.head.map((h) => <th key={h}>{h}</th>)}</tr></thead>
              <tbody>{out.rows.map((r, i) => <tr key={i}>{r.map((v, j) => <td key={j} className={typeof v === "number" ? "num r" : undefined}>{v}</td>)}</tr>)}</tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  );
}
