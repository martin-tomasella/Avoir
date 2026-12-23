import { useEffect, useState } from "react";
import { Printer, ShieldCheck, ShieldAlert } from "lucide-react";
import { supabase } from "../lib/supabase";

type Receipt = { id: string; template: string | null; ts: string; data: Record<string, unknown>; files: unknown; lat: number | null; lon: number | null;
  asset: string | null; client: string | null; hash: string | null; intact: boolean };

/** AV-11 — Comprobante imprimible de un formulario, con verificación de integridad. */
export default function ReceiptScreen({ params }: { params: URLSearchParams }) {
  const id = params.get("id") ?? "";
  const [r, setR] = useState<Receipt | null | undefined>(undefined);
  useEffect(() => { supabase.rpc("form_receipt", { p_id: id }).then(({ data }) => setR((data as Receipt) ?? null)); }, [id]);
  if (r === undefined) return <div className="loading" role="status">Cargando…</div>;
  if (!r) return <div className="page narrow"><p>Comprobante no encontrado.</p></div>;
  const files = Array.isArray(r.files) ? (r.files as { url?: string; path?: string; name?: string }[]) : [];
  return (
    <div className="page narrow">
      <div className="no-print"><button className="btn" onClick={() => window.print()}><Printer size={14} /> Imprimir / guardar PDF</button></div>
      <section className="card">
        <h1>Comprobante · {r.template ?? "Formulario"}</h1>
        <p>{new Date(r.ts).toLocaleString("es-AR", { hourCycle: "h23" })}{r.asset ? ` · ${r.asset}` : ""}{r.client ? ` · Cliente: ${r.client}` : ""}</p>
        {r.lat != null && <p className="hint">Ubicación al enviar: {r.lat.toFixed(5)}, {r.lon!.toFixed(5)}</p>}
        <table className="tbl"><tbody>{Object.entries(r.data ?? {}).map(([k, v]) => <tr key={k}><th>{k}</th><td>{typeof v === "object" ? JSON.stringify(v) : String(v)}</td></tr>)}</tbody></table>
        {files.length > 0 && <div className="toolbar" style={{ marginTop: 12 }}>{files.map((f, i) => f.url ? <img key={i} src={f.url} alt={f.name ?? "Adjunto"} style={{ maxWidth: 220, borderRadius: 8 }} /> : <span key={i} className="hint">{f.name ?? f.path}</span>)}</div>}
        <p style={{ marginTop: 16, display: "flex", gap: 6, alignItems: "center", color: r.intact ? "var(--online)" : "var(--alarm)" }}>
          {r.intact ? <ShieldCheck size={16} /> : <ShieldAlert size={16} />}
          {r.intact ? "Comprobante íntegro: no fue modificado desde que se envió." : "ATENCIÓN: el contenido fue modificado después del envío."}
        </p>
        <p className="hint" style={{ wordBreak: "break-all" }}>Huella SHA-256: {r.hash}</p>
      </section>
    </div>
  );
}
