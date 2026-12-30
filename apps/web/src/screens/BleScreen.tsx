import { Bluetooth } from "lucide-react";
import { canConfig, useMe } from "../lib/me";
import { Crud, Tag, fmtDateTime, useRefs } from "../components/Crud";
import { href } from "../lib/route";

/** AV-05 — Herramientas y equipos con beacon BLE: la app de cualquier técnico los detecta al pasar cerca. */
export default function BleScreen() {
  const me = useMe();
  const refs = useRefs(["asset", "geozone"]);
  return (
    <Crud
      table="ble_tag" title="Activos con beacon"
      sub="Pegale un beacon Bluetooth a herramientas, contenedores o equipos. Cada vez que un técnico con la app pasa cerca, queda registrado dónde y cuándo se vio. Si un activo crítico no se ve en los días que indiques, o aparece fuera de su geozona, salta una alarma."
      icon={Bluetooth} edit={canConfig(me.role)} refs={refs} newLabel="Nuevo activo" order={["name", true]}
      defaults={{ critical: false, alert_after_days: 3 }}
      search={(r) => `${r.name} ${r.uid}`}
      empty="Cargá el primer activo con el identificador (MAC) de su beacon."
      fields={[
        { key: "name", label: "Nombre", type: "text", required: true, placeholder: "Taladro Bosch #3" },
        { key: "uid", label: "Identificador del beacon (MAC)", type: "text", required: true, placeholder: "AA:BB:CC:DD:EE:FF" },
        { key: "critical", label: "Crítico (avisar si no se ve)", type: "bool" },
        { key: "alert_after_days", label: "Avisar si no se ve en (días)", type: "number" },
        { key: "geozone_id", label: "Tiene que estar en la geozona (opcional)", type: "ref", ref: "geozone" },
      ]}
      columns={[
        { label: "Activo", render: (r) => <b>{r.name}</b> },
        { label: "Beacon", render: (r) => <code>{r.uid}</code> },
        { label: "Visto por última vez", num: true, render: (r) => r.last_seen_at ? fmtDateTime(r.last_seen_at) : <span className="muted">Nunca</span> },
        { label: "Por", render: (r, rf) => rf.asset.get(r.last_seen_by) ?? "—" },
        { label: "Dónde", render: (r) => r.last_geom ? <a href={href("mapa", { tag: r.id })}>Ver en mapa</a> : "—" },
        { label: "Geozona", render: (r, rf) => rf.geozone.get(r.geozone_id) ?? "—" },
        { label: "Alerta", render: (r) => r.critical ? <Tag text={`Crítico · ${r.alert_after_days} d`} tone="recent" /> : <span className="muted">No</span> },
      ]}
    />
  );
}
