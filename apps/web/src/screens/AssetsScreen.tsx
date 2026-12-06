import { Smartphone, Cpu, Truck } from "lucide-react";
import { useFleet } from "../lib/fleet";
import { ago, maskId } from "../lib/telemetry";
import { href } from "../lib/route";
import { Empty, PageHead, StateTag } from "../components/ui";

// Listado de solo lectura; el alta/edición de activos queda para la fase B.
export default function AssetsScreen() {
  const { assets, loaded } = useFleet();
  return (
    <div className="page">
      <PageHead title="Activos" sub={`${assets.length} activos · personas, vehículos y trackers`} />
      {loaded && !assets.length ? <Empty icon={Truck} title="Todavía no hay activos" /> : (
        <section className="card">
          <div className="tbl-wrap">
            <table className="tbl">
              <thead><tr><th>Activo</th><th>Grupo</th><th>Dispositivo</th><th>Identificador</th><th>Estado</th><th>Último reporte</th></tr></thead>
              <tbody>
                {[...assets].sort((a, b) => a.name.localeCompare(b.name)).map((a) => (
                  <tr key={a.asset_id}>
                    <td><a href={href("mapa", { asset: a.asset_id })}><b>{a.name}</b></a><br /><small className="muted">{a.cargo ?? "—"}</small></td>
                    <td>{a.group_name ?? "—"}</td>
                    <td>{a.device ? <span className="dev">{a.device.kind === "app" ? <Smartphone size={13} aria-hidden="true" /> : <Cpu size={13} aria-hidden="true" />}{a.device.kind === "app" ? "App" : "Tracker"}{a.device.model ? ` · ${a.device.model}` : ""}</span> : <span className="muted">Sin dispositivo</span>}</td>
                    <td className="num">{a.device ? maskId(a.device.identifier) : "—"}</td>
                    <td><StateTag state={a.state} /></td>
                    <td className="num">{ago(a.lastSeen)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </section>
      )}
    </div>
  );
}
