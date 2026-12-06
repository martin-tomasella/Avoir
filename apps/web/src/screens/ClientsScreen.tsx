import { useState } from "react";
import { Building2, Briefcase } from "lucide-react";
import { canTasks, useMe } from "../lib/me";
import { Crud, useRefs, type Field } from "../components/Crud";

const CLIENT_FIELDS: Field[] = [
  { key: "name", label: "Nombre o razón social", type: "text", required: true },
  { key: "tax_id", label: "CUIT", type: "text", placeholder: "30-12345678-9" },
  { key: "contact", label: "Contacto", type: "text" },
  { key: "phone", label: "Teléfono", type: "text" },
  { key: "email", label: "Email", type: "text" },
  { key: "address", label: "Dirección", type: "text" },
  { key: "portfolio_id", label: "Cartera", type: "ref", ref: "portfolio" },
  { key: "control_point_id", label: "Ubicación (punto de control)", type: "ref", ref: "control_point" },
  { key: "notes", label: "Notas", type: "textarea" },
  { key: "active", label: "Activo", type: "bool" },
];

/** Clientes y Carteras en una pantalla con dos vistas. */
export default function ClientsScreen() {
  const me = useMe();
  const edit = canTasks(me.role);
  const [view, setView] = useState<"clientes" | "carteras">("clientes");
  const refs = useRefs(["portfolio", "control_point", "asset"]);
  const tabs = (
    <div className="seg" role="group" aria-label="Vista">
      <button className={view === "clientes" ? "on" : ""} onClick={() => setView("clientes")}>Clientes</button>
      <button className={view === "carteras" ? "on" : ""} onClick={() => setView("carteras")}>Carteras</button>
    </div>
  );
  return view === "clientes" ? (
    <Crud
      key="c" table="client" title="Clientes" sub="Clientes, contacto, cartera y ubicación (punto de control) para visitas y tareas."
      icon={Building2} edit={edit} refs={refs} newLabel="Nuevo cliente" order={["name", true]} defaults={{ active: true }}
      fields={CLIENT_FIELDS} filter={tabs}
      search={(r, rf) => `${r.name} ${r.tax_id ?? ""} ${r.contact ?? ""} ${r.address ?? ""} ${rf.portfolio.get(r.portfolio_id) ?? ""}`}
      empty="Cargá el primero con “Nuevo cliente”."
      columns={[
        { label: "Cliente", render: (r) => <b>{r.name}</b> },
        { label: "Contacto", render: (r) => [r.contact, r.phone].filter(Boolean).join(" · ") || <span className="muted">—</span> },
        { label: "Dirección", render: (r) => r.address ?? <span className="muted">—</span> },
        { label: "Cartera", render: (r, rf) => rf.portfolio.get(r.portfolio_id) ?? <span className="muted">—</span> },
        { label: "Ubicación", render: (r, rf) => rf.control_point.get(r.control_point_id) ?? <span className="muted">Sin ubicar</span> },
        { label: "Estado", render: (r) => r.active ? "Activo" : <span className="muted">Inactivo</span> },
      ]}
    />
  ) : (
    <Crud
      key="p" table="portfolio" title="Carteras" sub="Agrupan clientes y tienen un responsable en campo."
      icon={Briefcase} edit={edit} refs={refs} newLabel="Nueva cartera" order={["name", true]} filter={tabs}
      fields={[
        { key: "name", label: "Nombre", type: "text", required: true },
        { key: "asset_id", label: "Responsable en campo", type: "ref", ref: "asset" },
      ]}
      empty="Creá una cartera y asignale clientes desde Clientes."
      columns={[
        { label: "Cartera", render: (r) => <b>{r.name}</b> },
        { label: "Responsable", render: (r, rf) => rf.asset.get(r.asset_id) ?? <span className="muted">—</span> },
      ]}
    />
  );
}
