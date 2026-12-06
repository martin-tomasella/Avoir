import { Tags } from "lucide-react";
import { canConfig, useMe } from "../lib/me";
import { Crud, useRefs } from "../components/Crud";

// Mismo set de íconos que la app (task_type.icon).
const ICONS: [string, string][] = [
  ["wrench", "Herramienta"], ["zap", "Electricidad"], ["alert", "Alerta"], ["search", "Inspección"], ["truck", "Vehículo"],
  ["box", "Paquete"], ["shield", "Seguridad"], ["home", "Edificio"], ["clipboard", "Planilla"], ["camera", "Foto"],
];
const ICON_LABEL = Object.fromEntries(ICONS);

/** Tipologías de tarea: color e ícono en la app, y formulario que se propone por defecto. */
export default function TaskTypesScreen() {
  const me = useMe();
  const refs = useRefs(["form_template"]);
  return (
    <Crud
      table="task_type" title="Tipos de tarea" sub="Cada tipología tiene color e ícono en la app y puede proponer un formulario."
      icon={Tags} edit={canConfig(me.role)} refs={refs} newLabel="Nueva tipología" order={["name", true]}
      defaults={{ color: "#22d3ee", icon: "wrench" }}
      empty="Creá tipologías como Instalación, Reparación o Inspección."
      fields={[
        { key: "name", label: "Nombre", type: "text", required: true },
        { key: "color", label: "Color", type: "color", required: true },
        { key: "icon", label: "Ícono", type: "select", options: ICONS, required: true },
        { key: "form_template_id", label: "Formulario por defecto", type: "ref", ref: "form_template" },
      ]}
      columns={[
        { label: "Tipología", render: (r) => <b style={{ color: r.color }}>{r.name}</b> },
        { label: "Color", render: (r) => <span style={{ display: "inline-block", width: 14, height: 14, borderRadius: 4, background: r.color, verticalAlign: "middle" }} /> },
        { label: "Ícono", render: (r) => ICON_LABEL[r.icon] ?? r.icon },
        { label: "Formulario", render: (r, rf) => rf.form_template.get(r.form_template_id) ?? <span className="muted">—</span> },
      ]}
    />
  );
}
