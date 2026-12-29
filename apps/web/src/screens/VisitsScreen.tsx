import { useState } from "react";
import { CalendarCheck } from "lucide-react";
import { canTasks, useMe } from "../lib/me";
import { Crud, Tag, fmtDateTime, useRefs } from "../components/Crud";

export const VISIT_STATUS: [string, string][] = [
  ["scheduled", "Programada"], ["in_progress", "En curso"], ["done", "Realizada"], ["missed", "No realizada"], ["cancelled", "Cancelada"],
];
const LABEL = Object.fromEntries(VISIT_STATUS);
const TONE = { scheduled: "recent", in_progress: "online", done: "online", missed: "alarm", cancelled: "offline" } as const;

const day = (d: Date) => d.toISOString().slice(0, 10);

/** Agenda de visitas a clientes: por día o próximas. */
export default function VisitsScreen() {
  const me = useMe();
  const refs = useRefs(["client", "asset"]);
  const [on, setOn] = useState<string>(""); // "" = todas
  const filter = (
    <>
      <div className="seg" role="group" aria-label="Período">
        <button className={on === "" ? "on" : ""} onClick={() => setOn("")}>Todas</button>
        <button className={on === day(new Date()) ? "on" : ""} onClick={() => setOn(day(new Date()))}>Hoy</button>
      </div>
      <label className="field" style={{ margin: 0 }}>
        <span className="sr-only">Día</span>
        <input type="date" value={on} onChange={(e) => setOn(e.target.value)} aria-label="Día" />
      </label>
    </>
  );
  return (
    <Crud
      table="visit" title="Visitas" sub="Agenda de visitas a clientes. El agente las inicia y cierra desde la app."
      icon={CalendarCheck} edit={canTasks(me.role)} refs={refs} newLabel="Nueva visita" order={["scheduled_at", true]}
      defaults={{ status: "scheduled", service_min: 20 }} filter={filter}
      rowFilter={(r) => !on || day(new Date(r.scheduled_at)) === on}
      search={(r, rf) => `${rf.client.get(r.client_id) ?? ""} ${rf.asset.get(r.asset_id) ?? ""} ${LABEL[r.status]}`}
      empty="Programá la primera con “Nueva visita”."
      fields={[
        { key: "client_id", label: "Cliente", type: "ref", ref: "client", required: true },
        { key: "asset_id", label: "Asignada a", type: "ref", ref: "asset" },
        { key: "scheduled_at", label: "Fecha y hora", type: "datetime", required: true },
        { key: "window_from", label: "El cliente recibe desde (opcional)", type: "time" },
        { key: "window_to", label: "Hasta (opcional)", type: "time" },
        { key: "service_min", label: "Duración estimada (minutos)", type: "number", required: true },
        { key: "status", label: "Estado", type: "select", options: VISIT_STATUS, required: true },
        { key: "notes", label: "Notas", type: "textarea" },
      ]}
      columns={[
        { label: "Fecha", num: true, render: (r) => fmtDateTime(r.scheduled_at) },
        { label: "Cliente", render: (r, rf) => <b>{rf.client.get(r.client_id) ?? "—"}</b> },
        { label: "Asignada a", render: (r, rf) => rf.asset.get(r.asset_id) ?? <span className="muted">Sin asignar</span> },
        { label: "Estado", render: (r) => r.status === "scheduled" && r.en_route_at ? <Tag text="En camino" tone="online" /> : <Tag text={LABEL[r.status] ?? r.status} tone={TONE[r.status as keyof typeof TONE] ?? "offline"} /> },
        { label: "Llegada", num: true, render: (r) => r.checkin_at ? fmtDateTime(r.checkin_at) : <span className="muted">—</span> },
        { label: "Salida", num: true, render: (r) => r.checkout_at ? fmtDateTime(r.checkout_at) : <span className="muted">—</span> },
        { label: "Nota", num: true, render: (r) => r.rating ? <span title={r.rating_comment ?? ""}>{r.rating}/5</span> : <span className="muted">—</span> },
      ]}
      extra={(r) => r.rating ? <p style={{ marginTop: 12 }}><b>Calificación del cliente: {r.rating} de 5.</b>{r.rating_comment ? ` “${r.rating_comment}”` : ""}</p> : null}
    />
  );
}
