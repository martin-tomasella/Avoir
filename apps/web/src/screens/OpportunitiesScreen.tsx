import { useState } from "react";
import { TrendingUp } from "lucide-react";
import { canTasks, useMe } from "../lib/me";
import { Crud, Tag, fmtDate, money, useRefs, type Row } from "../components/Crud";

const STAGES: [string, string][] = [
  ["lead", "Contacto"], ["qualified", "Calificada"], ["proposal", "Propuesta"], ["won", "Ganada"], ["lost", "Perdida"],
];
const LABEL = Object.fromEntries(STAGES);
const TONE = { lead: "offline", qualified: "recent", proposal: "recent", won: "online", lost: "alarm" } as const;

/** Embudo comercial (CRM): oportunidades por etapa con totales. */
export default function OpportunitiesScreen() {
  const me = useMe();
  const refs = useRefs(["client", "asset"]);
  const [stage, setStage] = useState("");
  const funnel = (rows: Row[]) => (
    <div className="seg" role="group" aria-label="Etapa" style={{ marginBottom: 12 }}>
      <button className={stage === "" ? "on" : ""} onClick={() => setStage("")}>Todas <span className="n">{rows.length}</span></button>
      {STAGES.map(([k, l]) => {
        const in_ = rows.filter((r) => r.stage === k);
        return (
          <button key={k} className={stage === k ? "on" : ""} onClick={() => setStage(k)}>
            {l} <span className="n">{in_.length} · {money(in_.reduce((s, r) => s + Number(r.amount ?? 0), 0))}</span>
          </button>
        );
      })}
    </div>
  );
  return (
    <Crud
      table="opportunity" title="Oportunidades" sub="Negocios en curso por etapa, monto y fecha estimada de cierre."
      icon={TrendingUp} edit={canTasks(me.role)} refs={refs} newLabel="Nueva oportunidad" order={["created_at", false]}
      defaults={{ stage: "lead" }} top={funnel} rowFilter={(r) => !stage || r.stage === stage}
      search={(r, rf) => `${r.title} ${rf.client.get(r.client_id) ?? ""}`}
      empty="Cargá la primera con “Nueva oportunidad”."
      fields={[
        { key: "title", label: "Título", type: "text", required: true },
        { key: "client_id", label: "Cliente", type: "ref", ref: "client" },
        { key: "asset_id", label: "Vendedor", type: "ref", ref: "asset" },
        { key: "amount", label: "Monto", type: "number" },
        { key: "stage", label: "Etapa", type: "select", options: STAGES, required: true },
        { key: "expected_close", label: "Cierre estimado", type: "date" },
        { key: "notes", label: "Notas", type: "textarea" },
      ]}
      columns={[
        { label: "Oportunidad", render: (r) => <b>{r.title}</b> },
        { label: "Cliente", render: (r, rf) => rf.client.get(r.client_id) ?? <span className="muted">—</span> },
        { label: "Vendedor", render: (r, rf) => rf.asset.get(r.asset_id) ?? <span className="muted">—</span> },
        { label: "Monto", num: true, r: true, render: (r) => money(r.amount) },
        { label: "Etapa", render: (r) => <Tag text={LABEL[r.stage] ?? r.stage} tone={TONE[r.stage as keyof typeof TONE] ?? "offline"} /> },
        { label: "Cierre", num: true, render: (r) => fmtDate(r.expected_close) },
      ]}
    />
  );
}
