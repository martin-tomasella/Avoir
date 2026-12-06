import { useCallback, useEffect, useState } from "react";
import { Server, RefreshCw, Smartphone, Cpu, Inbox, CircleCheck, CircleX } from "lucide-react";
import { supabase, COLLECTOR_URL } from "../lib/supabase";
import { assetName, type DeviceStatus } from "../lib/data";
import { ago, freshness, fmtDuration, hourly, maskId } from "../lib/telemetry";
import { Empty, PageHead, Signal } from "../components/ui";

type Health = {
  uptime_s?: number; version?: string;
  app?: { requests?: number; ok?: number; errors?: number; last_ok_at?: string; last_error_at?: string; last_error?: string };
  tcp?: { listeners?: number; connections?: number };
};
type Probe = { ok: boolean; ms: number | null; at: number; body: Health | null; error?: string };
type Dev = {
  id: string; kind: "app" | "hardware"; identifier: string; model: string | null;
  status: DeviceStatus; status_at: string | null; last_report_at: string | null;
  asset: { person_name: string | null; alias: string | null } | null;
};
type Log = { id: number; device_id: string; source: "app" | "tracker"; received: number; pos: number; evt: number; rejected: number; at: string };

const today = () => { const d = new Date(); return new Date(d.getFullYear(), d.getMonth(), d.getDate()).toISOString(); };

async function probe(): Promise<Probe> {
  const t0 = performance.now();
  try {
    const r = await fetch(`${COLLECTOR_URL.replace(/\/$/, "")}/healthz`, { signal: AbortSignal.timeout(8000), cache: "no-store" });
    const ms = Math.round(performance.now() - t0);
    const body = r.headers.get("content-type")?.includes("json") ? ((await r.json()) as Health) : null;
    return { ok: r.ok, ms, at: Date.now(), body, error: r.ok ? undefined : `HTTP ${r.status}` };
  } catch (e) {
    const name = (e as Error).name;
    return { ok: false, ms: null, at: Date.now(), body: null,
      error: name === "TimeoutError" ? "No respondió en 8 s" : "Sin respuesta (caído, red o CORS no habilitado)" };
  }
}

export default function DiagnosticsScreen() {
  const [health, setHealth] = useState<Probe | null>(null);
  const [devs, setDevs] = useState<Dev[] | null>(null);
  const [counts, setCounts] = useState<Record<string, number>>({});
  const [logs, setLogs] = useState<Log[] | null>(null);
  const [day, setDay] = useState<Log[]>([]);
  const [err, setErr] = useState<string | null>(null);

  const check = useCallback(() => probe().then(setHealth), []);

  const load = useCallback(async () => {
    const since = today();
    const [d, l, t] = await Promise.all([
      supabase.from("device").select("id,kind,identifier,model,status,status_at,last_report_at,asset:asset_id(person_name,alias)")
        .eq("active", true).order("last_report_at", { ascending: false, nullsFirst: false }),
      supabase.from("ingest_log").select("*").order("at", { ascending: false }).limit(100),
      supabase.from("ingest_log").select("id,device_id,source,received,pos,evt,rejected,at").gte("at", since).limit(10000),
    ]);
    const e = d.error ?? l.error ?? t.error;
    setErr(e ? e.message : null);
    const list = (d.data ?? []) as unknown as Dev[];
    setDevs(list);
    setLogs((l.data ?? []) as Log[]);
    setDay((t.data ?? []) as Log[]);
    // ponytail: un count por dispositivo; pasar a una RPC agregada si la flota supera ~50 equipos.
    const c = await Promise.all(list.map((x) =>
      supabase.from("position").select("id", { count: "exact", head: true }).eq("device_id", x.id).gte("ts", since)
        .then((r) => [x.id, r.count ?? 0] as const)));
    setCounts(Object.fromEntries(c));
  }, []);

  useEffect(() => {
    check(); load();
    const a = setInterval(load, 10_000); // ingest_log no está en Realtime: polling
    const b = setInterval(check, 30_000);
    return () => { clearInterval(a); clearInterval(b); };
  }, [check, load]);

  const names = new Map((devs ?? []).map((d) => [d.id, assetName(d.asset)]));
  const tot = day.reduce((s, r) => ({ b: s.b + 1, rec: s.rec + r.received, pos: s.pos + r.pos, evt: s.evt + r.evt, rej: s.rej + r.rejected }),
    { b: 0, rec: 0, pos: 0, evt: 0, rej: 0 });
  const rejRate = tot.rec ? tot.rej / tot.rec : 0;

  return (
    <div className="page">
      <PageHead title="Diagnóstico" sub="¿Llegan los datos? Estado del colector, de cada equipo y de cada lote recibido hoy.">
        <button className="btn" onClick={() => { check(); load(); }}><RefreshCw size={15} /> Actualizar</button>
      </PageHead>
      {err && <div className="inline-err" role="alert">Error al leer datos: {err}</div>}

      <div className="diag-top">
        <Collector p={health} />
        <section className="card">
          <h2>Ingesta de hoy</h2>
          <dl className="stats wide">
            <div><dt>Lotes</dt><dd className="num">{tot.b.toLocaleString("es-AR")}</dd></div>
            <div><dt>Mensajes recibidos</dt><dd className="num">{tot.rec.toLocaleString("es-AR")}</dd></div>
            <div><dt>Posiciones</dt><dd className="num">{tot.pos.toLocaleString("es-AR")}</dd></div>
            <div><dt>Eventos</dt><dd className="num">{tot.evt.toLocaleString("es-AR")}</dd></div>
            <div><dt>Rechazados</dt><dd className={"num" + (tot.rej ? " bad" : "")}>{tot.rej.toLocaleString("es-AR")}</dd></div>
            <div><dt>Tasa de rechazo</dt><dd className={"num" + (rejRate > 0.05 ? " bad" : "")}>{(rejRate * 100).toLocaleString("es-AR", { maximumFractionDigits: 1 })}%</dd></div>
          </dl>
          <HourChart rows={day} />
        </section>
      </div>

      <section className="card">
        <h2>Dispositivos <span className="count">{devs?.length ?? 0}</span></h2>
        {devs && !devs.length ? <Empty icon={Smartphone} title="No hay dispositivos activos">Vinculá la app o un tracker a un activo para empezar a recibir datos.</Empty> : (
          <div className="tbl-wrap">
            <table className="tbl">
              <thead><tr><th>Activo</th><th>Tipo</th><th>Identificador</th><th>Último lote</th><th>Estado del equipo</th><th className="r">Posiciones hoy</th></tr></thead>
              <tbody>
                {(devs ?? []).map((d) => {
                  const f = freshness(d.last_report_at);
                  return (
                    <tr key={d.id}>
                      <td><b>{assetName(d.asset)}</b></td>
                      <td><span className="dev">{d.kind === "app" ? <Smartphone size={13} aria-hidden="true" /> : <Cpu size={13} aria-hidden="true" />}{d.kind === "app" ? "App" : "Tracker"}{d.model ? ` · ${d.model}` : ""}</span></td>
                      <td className="num" title="Enmascarado">{maskId(d.identifier)}</td>
                      <td><span className="dev"><Signal state={f} />{ago(d.last_report_at)}</span></td>
                      <td><StatusBits s={d.status} at={d.status_at} /></td>
                      <td className={"num r" + (counts[d.id] === 0 ? " bad" : "")}>{counts[d.id]?.toLocaleString("es-AR") ?? "…"}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section className="card">
        <h2>Últimos lotes <span className="count">{logs?.length ?? 0}</span><span className="muted small"> · se actualiza cada 10 s</span></h2>
        {logs && !logs.length ? <Empty icon={Inbox} title="Todavía no llegó ningún lote">Cuando la app o un tracker envíe datos, cada lote aparece acá con lo aceptado y lo rechazado.</Empty> : (
          <div className="tbl-wrap">
            <table className="tbl">
              <thead><tr><th>Hora</th><th>Activo</th><th>Origen</th><th className="r">Recibidos</th><th className="r">Posiciones</th><th className="r">Eventos</th><th className="r">Rechazados</th></tr></thead>
              <tbody>
                {(logs ?? []).map((r) => (
                  <tr key={r.id}>
                    <td className="num" title={new Date(r.at).toLocaleString("es-AR", { hourCycle: "h23" })}>{new Date(r.at).toLocaleTimeString("es-AR", { hourCycle: "h23" })}<small className="muted"> {ago(r.at)}</small></td>
                    <td>{names.get(r.device_id) ?? maskId(r.device_id)}</td>
                    <td>{r.source === "app" ? "App" : "Tracker"}</td>
                    <td className="num r">{r.received}</td>
                    <td className="num r">{r.pos}</td>
                    <td className="num r">{r.evt}</td>
                    <td className={"num r" + (r.rejected ? " bad" : "")}>{r.rejected}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  );
}

function Collector({ p }: { p: Probe | null }) {
  const b = p?.body;
  return (
    <section className={"card collector " + (p ? (p.ok ? "is-ok" : "is-down") : "")}>
      <h2><Server size={16} aria-hidden="true" /> Colector</h2>
      <div className="col-state" role="status">
        {!p ? <span className="muted">Verificando…</span> : p.ok
          ? <><CircleCheck size={22} aria-hidden="true" /><b>Funcionando</b></>
          : <><CircleX size={22} aria-hidden="true" /><b>No responde</b></>}
      </div>
      {p && !p.ok && <p className="muted">{p.error}</p>}
      <dl className="stats">
        <div><dt>Latencia</dt><dd className="num">{p?.ms != null ? `${p.ms} ms` : "—"}</dd></div>
        <div><dt>Activo hace</dt><dd className="num">{b?.uptime_s != null ? fmtDuration(b.uptime_s) : "—"}</dd></div>
        {b?.version && <div><dt>Versión</dt><dd className="num">{b.version}</dd></div>}
        {b?.app && <>
          <div><dt>Pedidos app</dt><dd className="num">{b.app.requests ?? "—"}</dd></div>
          <div><dt>OK / errores</dt><dd className="num">{b.app.ok ?? "—"} / <span className={b.app.errors ? "bad" : ""}>{b.app.errors ?? "—"}</span></dd></div>
          {b.app.last_ok_at && <div><dt>Último OK</dt><dd>{ago(b.app.last_ok_at)}</dd></div>}
          {b.app.last_error_at && <div><dt>Último error</dt><dd>{ago(b.app.last_error_at)}</dd></div>}
        </>}
        {b?.tcp && <div><dt>TCP (escuchas / conexiones)</dt><dd className="num">{b.tcp.listeners ?? "—"} / {b.tcp.connections ?? "—"}</dd></div>}
      </dl>
      {b?.app?.last_error && <p className="err-text" title="Último error informado por el colector">{b.app.last_error}</p>}
      <p className="muted small">{p ? `Verificado ${new Date(p.at).toLocaleTimeString("es-AR", { hourCycle: "h23" })} · ` : ""}{COLLECTOR_URL.replace(/^https?:\/\//, "")}</p>
    </section>
  );
}

function StatusBits({ s, at }: { s: DeviceStatus; at: string | null }) {
  const parts: string[] = [];
  if (typeof s?.battery === "number") parts.push(`Batería ${Math.round(s.battery)}%`);
  if (typeof s?.gps === "boolean") parts.push(s.gps ? "GPS encendido" : "GPS apagado");
  if (typeof s?.permissions === "string") parts.push(`Permiso: ${s.permissions}`);
  if (!parts.length) return <span className="muted">Sin datos</span>;
  const bad = s.gps === false || (typeof s.battery === "number" && s.battery < 20);
  return <span className={bad ? "bad" : ""} title={at ? `Informado ${ago(at)}` : undefined}>{parts.join(" · ")}</span>;
}

/** Posiciones por hora del día (barras); el título de cada barra indica también los lotes. */
function HourChart({ rows }: { rows: Log[] }) {
  const h = hourly(rows);
  const max = Math.max(1, ...h.map((x) => x.pos));
  const nowH = new Date().getHours();
  const W = 24 * 14, H = 96;
  return (
    <figure className="hours">
      <figcaption>Posiciones por hora <span className="muted">· máx. {max.toLocaleString("es-AR")}</span></figcaption>
      <svg viewBox={`0 0 ${W} ${H + 16}`} role="img" aria-label={`Posiciones por hora de hoy. Máximo ${max} en una hora.`}>
        <line x1="0" x2={W} y1={H} y2={H} className="axis" />
        {h.map((x, i) => {
          const bh = x.pos ? Math.max(2, (x.pos / max) * (H - 4)) : 0;
          return (
            <g key={i}>
              <title>{`${String(i).padStart(2, "0")} h: ${x.pos} posiciones en ${x.batches} lotes`}</title>
              <rect x={i * 14 + 2} y={H - bh} width="10" height={bh} rx="2" className={i === nowH ? "bar now" : i > nowH ? "bar future" : "bar"} />
              {x.batches > 0 && x.pos === 0 && <circle cx={i * 14 + 7} cy={H - 3} r="2" className="bar-dot" />}
              {i % 3 === 0 && <text x={i * 14 + 7} y={H + 12} textAnchor="middle">{String(i).padStart(2, "0")}</text>}
            </g>
          );
        })}
      </svg>
    </figure>
  );
}
