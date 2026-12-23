import { useEffect, useState } from "react";
import { supabase } from "../lib/supabase";

type T = { found: boolean; expired?: boolean; company?: string; client?: string; agent?: string; status?: string; scheduled_at?: string; eta?: string | null;
  checkin_at?: string | null; checkout_at?: string | null; position?: { lat: number; lon: number; ts: string } | null;
  destination?: { lat: number; lon: number } | null; receipt?: { ts: string; intact: boolean } | null };
const STATUS: Record<string, string> = { scheduled: "En camino", in_progress: "En tu domicilio", done: "Visita finalizada", missed: "No se pudo realizar", cancelled: "Cancelada" };
const hhmm = (s: string) => new Date(s).toLocaleTimeString("es-AR", { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });

/** NC-03 — Página pública (sin login) que ve el cliente final: quién viene, dónde está y a qué hora llega. */
export function PublicTracking({ token }: { token: string }) {
  const [t, setT] = useState<T | null>(null);
  useEffect(() => {
    const load = () => supabase.rpc("public_tracking", { p_token: token }).then(({ data }) => setT(data as T));
    load();
    const id = setInterval(load, 30_000);
    return () => clearInterval(id);
  }, [token]);
  if (!t) return <div className="loading" role="status">Cargando…</div>;
  if (!t.found) return <main className="page narrow"><h1>Link inválido</h1><p>Revisá el link que te enviaron.</p></main>;
  if (t.expired) return <main className="page narrow"><h1>Este seguimiento terminó</h1><p>Si necesitás algo, comunicate con la empresa.</p></main>;
  const map = t.position ?? t.destination;
  return (
    <main className="page narrow" aria-live="polite">
      <p className="hint">{t.company}</p>
      <h1>{STATUS[t.status ?? ""] ?? t.status}</h1>
      <p>{t.agent ? <><b>{t.agent}</b> {t.status === "scheduled" ? "está yendo a" : "atiende a"}</> : "Visita a"} <b>{t.client}</b>.</p>
      {t.status === "scheduled" && t.eta && <p style={{ fontSize: "1.4rem" }}>Llegada estimada: <b>{hhmm(t.eta)}</b></p>}
      {t.checkin_at && <p>Llegó a las {hhmm(t.checkin_at)}{t.checkout_at ? ` · terminó a las ${hhmm(t.checkout_at)}` : ""}.</p>}
      {map && (
        <iframe title="Mapa" width="100%" height="320" style={{ border: 0, borderRadius: 12 }} loading="lazy"
          src={`https://www.openstreetmap.org/export/embed.html?bbox=${map.lon - 0.01},${map.lat - 0.008},${map.lon + 0.01},${map.lat + 0.008}&layer=mapnik&marker=${map.lat},${map.lon}`} />
      )}
      {t.position && <p className="hint">Ubicación actualizada {hhmm(t.position.ts)}. Se refresca sola.</p>}
      {t.receipt && <p>Comprobante registrado a las {hhmm(t.receipt.ts)} · {t.receipt.intact ? "verificado" : "con modificaciones"}.</p>}
    </main>
  );
}
