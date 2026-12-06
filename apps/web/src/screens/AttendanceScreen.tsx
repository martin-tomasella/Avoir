// Asistencia: lo que la app informa de la jornada (fichajes, pausas, seguimiento) y los
// pedidos de ausencia. Aprobar un pedido crea la excepción al horario: la app deja de
// seguir a esa persona en esos días. La regla la decide la empresa, no el empleado.
import { useEffect, useMemo, useState } from "react";
import { UserCheck, Check, X } from "lucide-react";
import { canTasks, errText, useMe } from "../lib/me";
import { Empty, PageHead } from "../components/ui";
import { Tag, db, fmtDate, useRefs, type Row } from "../components/Crud";

const TYPES = ["shift_start", "shift_end", "pause_start", "pause_end", "absence_request", "tracking_on", "tracking_off"];
const LABEL: Record<string, string> = {
  shift_start: "Entrada", shift_end: "Salida", pause_start: "Inicio de pausa", pause_end: "Fin de pausa",
  absence_request: "Pedido de ausencia", tracking_on: "Ubicación activa", tracking_off: "Ubicación detenida",
};
const REASON: Record<string, string> = {
  illness: "Enfermedad", permission: "Permiso", personal: "Personal", other: "Otro",
  schedule: "por horario", no_permission: "sin permiso de ubicación", gps_error: "GPS apagado o sin señal",
  logout: "cerró sesión", service_stopped: "app detenida",
};
const hhmm = (t: string) => new Date(t).toLocaleTimeString("es-AR", { hour: "2-digit", minute: "2-digit" });
const today = () => new Date(Date.now() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 10);

function detail(e: Row): string {
  const p = e.payload ?? {};
  if (e.type === "pause_start") return p.reason ?? "";
  if (e.type === "absence_request") return `${REASON[p.reason] ?? p.reason ?? ""} · ${fmtDate(p.from)} al ${fmtDate(new Date(new Date(p.to).getTime() - 864e5).toISOString())}${p.note ? ` · “${p.note}”` : ""}`;
  if (e.type === "tracking_off" || e.type === "tracking_on") return REASON[p.reason] ?? p.reason ?? "";
  return "";
}

export default function AttendanceScreen() {
  const me = useMe();
  const edit = canTasks(me.role);
  const refs = useRefs(["asset"]);
  const [day, setDay] = useState(today());
  const [events, setEvents] = useState<Row[] | null>(null);
  const [requests, setRequests] = useState<Row[]>([]);
  const [reviews, setReviews] = useState<Map<number, string>>(new Map());
  const [err, setErr] = useState<string | null>(null);

  async function load() {
    const from = new Date(day + "T00:00"), to = new Date(from.getTime() + 864e5);
    const [ev, rq, rv] = await Promise.all([
      db.from("event").select("id,asset_id,type,ts,payload").in("type", TYPES)
        .gte("ts", from.toISOString()).lt("ts", to.toISOString()).order("ts"),
      db.from("event").select("id,asset_id,type,ts,payload").eq("type", "absence_request")
        .gte("ts", new Date(Date.now() - 60 * 864e5).toISOString()).order("ts", { ascending: false }),
      db.from("event_review").select("event_id,status"),
    ]);
    setErr(errText(ev.error ?? rq.error ?? rv.error));
    setEvents(ev.data ?? []);
    setRequests(rq.data ?? []);
    setReviews(new Map(((rv.data ?? []) as Row[]).map((r) => [r.event_id, r.status])));
  }
  useEffect(() => { load(); /* eslint-disable-next-line react-hooks/exhaustive-deps */ }, [day]);

  // Resumen del día por persona: primera entrada, última salida, minutos en pausa, cortes de ubicación.
  const summary = useMemo(() => {
    const m = new Map<string, { in?: string; out?: string; pause: number; pauseFrom?: string; cuts: number }>();
    for (const e of events ?? []) {
      const s = m.get(e.asset_id) ?? { pause: 0, cuts: 0 };
      if (e.type === "shift_start" && !s.in) s.in = e.ts;
      if (e.type === "shift_end") s.out = e.ts;
      if (e.type === "pause_start") s.pauseFrom = e.ts;
      if (e.type === "pause_end" && s.pauseFrom) { s.pause += (+new Date(e.ts) - +new Date(s.pauseFrom)) / 60000; s.pauseFrom = undefined; }
      if (e.type === "tracking_off" && e.payload?.reason !== "schedule") s.cuts++;
      m.set(e.asset_id, s);
    }
    return [...m.entries()];
  }, [events]);

  const pending = requests.filter((r) => !reviews.has(r.id));

  async function decide(e: Row, ok: boolean) {
    const p = e.payload ?? {};
    let exception_id: string | null = null;
    if (ok) {
      const { data, error } = await db.from("schedule_exception").insert({
        company_id: me.company_id, asset_id: e.asset_id, kind: p.reason === "illness" ? "leave" : "absence",
        starts_at: p.from, ends_at: p.to, note: `${REASON[p.reason] ?? "Ausencia"}${p.note ? `: ${p.note}` : ""} (pedido desde la app)`,
      }).select("id").single();
      if (error) return setErr(errText(error));
      exception_id = data.id;
    }
    const { error } = await db.from("event_review").insert({ event_id: e.id, company_id: me.company_id, status: ok ? "approved" : "rejected", exception_id });
    if (error) return setErr(errText(error));
    load();
  }

  return (
    <div className="page">
      <PageHead title="Asistencia" sub="Fichajes, pausas y estado del seguimiento que informa la app, y pedidos de ausencia.">
        <input type="date" value={day} max={today()} onChange={(e) => setDay(e.target.value || today())} aria-label="Día" />
      </PageHead>
      {err && <div className="inline-err" role="alert">{err}</div>}

      <section className="card" style={{ marginBottom: 16 }}>
        <header style={{ padding: "12px 16px" }}><h2>Pedidos de ausencia pendientes</h2></header>
        {!pending.length ? <p className="hint" style={{ padding: "0 16px 16px" }}>No hay pedidos pendientes.</p> : (
          <div className="tbl-wrap">
            <table className="tbl">
              <thead><tr><th>Pedido</th><th>Persona</th><th>Detalle</th>{edit && <th className="r">Decisión</th>}</tr></thead>
              <tbody>
                {pending.map((e) => (
                  <tr key={e.id}>
                    <td className="num">{fmtDate(e.ts)} {hhmm(e.ts)}</td>
                    <td><b>{refs.asset.get(e.asset_id) ?? "—"}</b></td>
                    <td>{detail(e)}</td>
                    {edit && (
                      <td className="r" style={{ whiteSpace: "nowrap" }}>
                        <button className="btn sm primary" onClick={() => decide(e, true)}><Check size={14} /> Aprobar</button>{" "}
                        <button className="btn sm ghost" onClick={() => decide(e, false)}><X size={14} /> Rechazar</button>
                      </td>
                    )}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section className="card" style={{ marginBottom: 16 }}>
        <header style={{ padding: "12px 16px" }}><h2>Resumen del {fmtDate(day)}</h2></header>
        {!summary.length ? <Empty icon={UserCheck} title="Sin registros ese día">La app informa entradas, salidas, pausas y cortes de ubicación.</Empty> : (
          <div className="tbl-wrap">
            <table className="tbl">
              <thead><tr><th>Persona</th><th>Entrada</th><th>Salida</th><th className="r">Pausas</th><th>Ubicación</th></tr></thead>
              <tbody>
                {summary.map(([a, s]) => (
                  <tr key={a}>
                    <td><b>{refs.asset.get(a) ?? "—"}</b></td>
                    <td className="num">{s.in ? hhmm(s.in) : <span className="muted">Sin marcar</span>}</td>
                    <td className="num">{s.out ? hhmm(s.out) : <span className="muted">—</span>}</td>
                    <td className="num r">{Math.round(s.pause)} min</td>
                    <td>{s.cuts ? <Tag text={`${s.cuts} corte${s.cuts > 1 ? "s" : ""}`} tone="alarm" /> : <Tag text="Sin cortes" tone="online" />}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section className="card">
        <header style={{ padding: "12px 16px" }}><h2>Registro</h2></header>
        {!events?.length ? <p className="hint" style={{ padding: "0 16px 16px" }}>Sin eventos.</p> : (
          <div className="tbl-wrap">
            <table className="tbl">
              <thead><tr><th>Hora</th><th>Persona</th><th>Evento</th><th>Detalle</th></tr></thead>
              <tbody>
                {events.map((e) => (
                  <tr key={e.id}>
                    <td className="num">{hhmm(e.ts)}</td>
                    <td>{refs.asset.get(e.asset_id) ?? "—"}</td>
                    <td>{e.type === "tracking_off" && e.payload?.reason !== "schedule" ? <Tag text={LABEL[e.type]} tone="alarm" /> : LABEL[e.type] ?? e.type}</td>
                    <td className="muted">{detail(e)}{e.type === "absence_request" && reviews.has(e.id) ? ` · ${reviews.get(e.id) === "approved" ? "aprobado" : "rechazado"}` : ""}</td>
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
