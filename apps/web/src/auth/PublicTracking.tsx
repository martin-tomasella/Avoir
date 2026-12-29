import { useEffect, useRef, useState } from "react";
import maplibregl from "maplibre-gl";
import "maplibre-gl/dist/maplibre-gl.css";
import { supabase } from "../lib/supabase";
import { fitTo, useMapView } from "../lib/map";

type Pt = { lat: number; lon: number };
type T = { found: boolean; expired?: boolean; company?: string; client?: string; agent?: string; status?: string; scheduled_at?: string; eta?: string | null;
  checkin_at?: string | null; checkout_at?: string | null; position?: (Pt & { ts: string }) | null; destination?: Pt | null; receipt?: { ts: string; intact: boolean } | null };
const STATUS: Record<string, string> = { scheduled: "Visita programada", en_route: "En camino", in_progress: "Llegó", done: "Visita finalizada", missed: "No se pudo realizar", cancelled: "Visita cancelada" };
const hhmm = (s: string) => new Date(s).toLocaleTimeString("es-AR", { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });

/** NC-03 — Página pública (sin login) que ve el cliente final: quién viene, dónde está y a qué hora llega. */
export function PublicTracking({ token }: { token: string }) {
  const [t, setT] = useState<T | null>(null);
  const [down, setDown] = useState(false);
  useEffect(() => {
    // Si falla la red se conserva lo último que se vio.
    const load = () => supabase.rpc("public_tracking", { p_token: token }).then(({ data, error }) => { setDown(!!error); if (!error) setT(data as T); });
    load();
    const id = setInterval(load, 30_000);
    return () => clearInterval(id);
  }, [token]);
  if (!t) return <div className="loading" role="status">{down ? "Sin conexión. Reintentando…" : "Cargando…"}</div>;
  if (!t.found) return <main className="page narrow"><h1>Link inválido</h1><p>Revisá el link que te enviaron.</p></main>;
  if (t.expired) return <main className="page narrow"><h1>Este seguimiento terminó</h1><p>Si necesitás algo, comunicate con la empresa.</p></main>;
  const who = t.agent ? <b>{t.agent}</b> : "El técnico";
  return (
    <main className="page narrow">
      <p className="hint">{t.company}</p>
      <div aria-live="polite">
        <h1>{STATUS[t.status ?? ""] ?? t.status}</h1>
        {t.status === "scheduled" && <p>{who} te visita {new Date(t.eta ?? t.scheduled_at!).toLocaleDateString("es-AR", { weekday: "long", day: "numeric", month: "long" })} cerca de las <b>{hhmm(t.eta ?? t.scheduled_at!)}</b>. Cuando salga para tu dirección lo vas a ver en el mapa.</p>}
        {t.status === "en_route" && <><p>{who} va hacia <b>{t.client}</b>.</p>{t.eta && <p style={{ fontSize: "1.4rem" }}>Llega cerca de las <b>{hhmm(t.eta)}</b></p>}</>}
        {t.checkin_at && <p>{who} llegó a las {hhmm(t.checkin_at)}{t.checkout_at ? ` y terminó a las ${hhmm(t.checkout_at)}` : ""}.</p>}
      </div>
      {t.status === "en_route" && t.position && <LiveMap at={t.position} to={t.destination ?? null} />}
      {t.status === "en_route" && <p className="hint">{t.position ? `Ubicación de las ${hhmm(t.position.ts)}. Se actualiza sola.` : "Esperando la ubicación."}{down && " Sin conexión: reintentando."}</p>}
      {t.receipt && <p>Comprobante registrado a las {hhmm(t.receipt.ts)} · {t.receipt.intact ? "verificado" : "con modificaciones"}.</p>}
    </main>
  );
}

function LiveMap({ at, to }: { at: Pt; to: Pt | null }) {
  const { el, map } = useMapView();
  const marks = useRef<{ at?: maplibregl.Marker; to?: maplibregl.Marker }>({});
  useEffect(() => {
    if (!map) return;
    const m = marks.current = { at: new maplibregl.Marker({ color: "#e86bd8" }).setLngLat([at.lon, at.lat]).addTo(map), to: to ? new maplibregl.Marker({ color: "#0f8250" }).setLngLat([to.lon, to.lat]).addTo(map) : undefined };
    fitTo(map, to ? [at, to] : [at]);
    return () => { m.at.remove(); m.to?.remove(); };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [map]);
  useEffect(() => { marks.current.at?.setLngLat([at.lon, at.lat]); }, [at.lat, at.lon]);
  return <div ref={el} role="img" aria-label="Mapa con la ubicación del técnico y tu dirección" style={{ height: 340, borderRadius: 14, overflow: "hidden", position: "relative" }} />;
}
