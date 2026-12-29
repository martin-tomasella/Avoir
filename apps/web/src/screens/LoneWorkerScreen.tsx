import { ShieldAlert } from "lucide-react";
import { canConfig, useMe } from "../lib/me";
import { Crud, Tag, useRefs } from "../components/Crud";

const SENS: [string, string][] = [["baja", "Baja"], ["media", "Media"], ["alta", "Alta"]];

/** AV-01 — Políticas de hombre solo: cada cuánto la app pregunta "¿Estás bien?" y si detecta caídas. */
export default function LoneWorkerScreen() {
  const me = useMe();
  const refs = useRefs(["asset", "group"]);
  return (
    <Crud
      table="lone_worker_policy" title="Hombre solo"
      sub="La app le pregunta “¿Estás bien?” a la persona cada cierto tiempo. Si no responde en 5 minutos, o si se cae y no confirma, salta una alarma con su última ubicación. El control también corre en el servidor: si el teléfono se apaga o queda sin señal, igual avisa."
      icon={ShieldAlert} edit={canConfig(me.role)} refs={refs} newLabel="Nueva política" order={["name", true]}
      defaults={{ interval_min: 30, start_time: "00:00", end_time: "23:59", fall_detection: true, fall_sensitivity: "media", active: true }}
      search={(r, rf) => `${r.name} ${rf.asset.get(r.asset_id) ?? rf.group.get(r.group_id) ?? "toda la empresa"}`}
      empty="Creá una política: por ejemplo, vigiladores nocturnos cada 30 minutos con detección de caídas."
      fields={[
        { key: "name", label: "Nombre", type: "text", required: true, placeholder: "Vigilancia nocturna" },
        { key: "asset_id", label: "Persona", type: "ref", ref: "asset" },
        { key: "group_id", label: "O un grupo (persona y grupo vacíos = toda la empresa)", type: "ref", ref: "group" },
        { key: "interval_min", label: "Preguntar cada (minutos, 15 a 120)", type: "number", required: true },
        { key: "start_time", label: "Desde", type: "time", required: true },
        { key: "end_time", label: "Hasta (puede ser del día siguiente)", type: "time", required: true },
        { key: "fall_detection", label: "Detectar caídas", type: "bool" },
        { key: "fall_sensitivity", label: "Sensibilidad de caída", type: "select", options: SENS },
        { key: "active", label: "Activa", type: "bool" },
      ]}
      columns={[
        { label: "Política", render: (r) => <b>{r.name}</b> },
        { label: "Aplica a", render: (r, rf) => rf.asset.get(r.asset_id) ?? rf.group.get(r.group_id) ?? <span className="muted">Toda la empresa</span> },
        { label: "Cada", num: true, render: (r) => `${r.interval_min} min` },
        { label: "Horario", num: true, render: (r) => `${String(r.start_time).slice(0, 5)} a ${String(r.end_time).slice(0, 5)}` },
        { label: "Caídas", render: (r) => r.fall_detection ? `Sí (${r.fall_sensitivity})` : "No" },
        { label: "Estado", render: (r) => <Tag text={r.active ? "Activa" : "Pausada"} tone={r.active ? "online" : "offline"} /> },
      ]}
    />
  );
}
