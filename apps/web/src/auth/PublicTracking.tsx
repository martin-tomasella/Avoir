import { useEffect, useRef, useState, type FormEvent } from "react";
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
      {t.status === "done" && <Survey token={token} />}
      {t.receipt && <p>Comprobante registrado a las {hhmm(t.receipt.ts)} · {t.receipt.intact ? "verificado" : "con modificaciones"}.</p>}
    </main>
  );
}

/** AV-03 — Encuesta de 1 a 5 al terminar la visita. */
function Survey({ token }: { token: string }) {
  const [s, setS] = useState<{ ask: boolean; rating: number | null } | null>(null);
  const [n, setN] = useState(0);
  const [note, setNote] = useState("");
  const [msg, setMsg] = useState<string | null>(null);
  useEffect(() => { supabase.rpc("public_visit_survey" as never, { p_token: token } as never).then(({ data }) => setS(data as typeof s)); }, [token]);
  if (s?.rating) return <p>Calificaste la visita con {s.rating} de 5. ¡Gracias!</p>;
  if (!s?.ask) return null;
  async function send(e: FormEvent) {
    e.preventDefault();
    const { data, error } = await supabase.rpc("public_rate" as never, { p_token: token, p_rating: n, p_comment: note } as never);
    if (error || !data) setMsg("No se pudo guardar. Probá de nuevo."); else setS({ ask: false, rating: n });
  }
  return (
    <form className="card" onSubmit={send} style={{ display: "grid", gap: 12 }}>
      <fieldset style={{ border: 0, padding: 0, margin: 0 }}><legend><h2>¿Cómo te atendimos?</h2></legend>
        <div style={{ display: "grid", gridTemplateColumns: "repeat(5, 1fr)", gap: 8, margin: "8px 0" }}>{[1, 2, 3, 4, 5].map((i) => (
          <label key={i} className={"btn" + (n === i ? " primary" : "")} style={{ position: "relative", justifyContent: "center", cursor: "pointer", minHeight: 48 }}>
            <input type="radio" name="nota" value={i} checked={n === i} onChange={() => setN(i)} style={{ position: "absolute", inset: 0, width: "100%", height: "100%", margin: 0, opacity: 0, cursor: "pointer" }} />{i}</label>))}</div>
        <p className="hint">1 = muy mal · 5 = excelente</p></fieldset>
      <label className="field">Comentario (opcional)<textarea rows={3} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} /></label>
      {msg && <div className="inline-err" role="alert">{msg}</div>}
      <div><button className="btn primary" disabled={!n}>Enviar</button></div>
    </form>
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
