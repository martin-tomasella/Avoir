import { createContext, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { supabase } from "./supabase";
import { URGENT_ALARMS, buildFleet, fetchDevices, fetchLiveAssets, fetchOpenAlarms, type Device, type FleetAsset, type LiveAsset } from "./data";

export type RtStatus = "connecting" | "live" | "down";

type Fleet = {
  assets: FleetAsset[];
  openAlarms: number;
  rt: RtStatus;
  loaded: boolean;
  error: string | null;
  updatedAt: number | null;
  reload: () => void;
};

const Ctx = createContext<Fleet | null>(null);
export const useFleet = () => useContext(Ctx)!;

// Beep de pánico sin archivos (WebAudio). El navegador lo bloquea si todavía no hubo interacción.
let audio: AudioContext | null = null;
function beep() {
  try {
    audio ??= new AudioContext();
    audio.resume();
    for (const t of [0, 0.32]) {
      const o = audio.createOscillator();
      const g = audio.createGain();
      o.frequency.value = 880;
      g.gain.value = 0.2;
      o.connect(g).connect(audio.destination);
      o.start(audio.currentTime + t);
      o.stop(audio.currentTime + t + 0.22);
    }
  } catch { /* sin audio disponible */ }
}

/** Estado compartido de la flota: una sola suscripción Realtime + polling de respaldo para toda la app. */
export function FleetProvider({ children }: { children: ReactNode }) {
  const [raw, setRaw] = useState<{ a: LiveAsset[]; d: Device[]; al: Map<string, string>; total: number }>({ a: [], d: [], al: new Map(), total: 0 });
  const [rt, setRt] = useState<RtStatus>("connecting");
  const [loaded, setLoaded] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [updatedAt, setUpdatedAt] = useState<number | null>(null);
  const [now, setNow] = useState(Date.now());
  const loadRef = useRef<() => void>(() => {});

  useEffect(() => {
    let alive = true;
    let live = false, last = 0;
    const load = async () => {
      last = Date.now();
      try {
        const [a, d, al] = await Promise.all([fetchLiveAssets(), fetchDevices(), fetchOpenAlarms()]);
        if (!alive) return;
        setRaw({ a, d, al: al.byAsset, total: al.total });
        setError(null);
        setUpdatedAt(Date.now());
        setNow(Date.now());
      } catch (e) {
        last = 0; // si falló, reintenta en el próximo sondeo
        if (alive) setError((e as Error).message ?? "No se pudieron cargar los activos");
      } finally {
        if (alive) setLoaded(true);
      }
    };
    loadRef.current = load;
    let t: ReturnType<typeof setTimeout> | undefined;
    // Tope y no espera: con muchos equipos reportando seguido, reiniciar el reloj en cada cambio no cargaría nunca.
    const soon = () => { t ??= setTimeout(() => { t = undefined; load(); }, 1000); };
    const ch = supabase
      .channel("fleet")
      .on("postgres_changes", { event: "UPDATE", schema: "public", table: "device" }, soon)
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "alarm" }, (p) => {
        if (URGENT_ALARMS.includes((p.new as { type?: string }).type ?? "")) beep();
        soon();
      })
      .on("postgres_changes", { event: "UPDATE", schema: "public", table: "alarm" }, soon)
      // SUBSCRIBED se repite tras cada reconexión: recargar para no perder lo ocurrido mientras tanto
      .subscribe((s) => {
        live = s === "SUBSCRIBED";
        if (live) { setRt("live"); load(); }
        else if (s === "CHANNEL_ERROR" || s === "TIMED_OUT" || s === "CLOSED") setRt("down");
      });
    // En vivo los cambios llegan solos: el sondeo queda de respaldo cada 2 min. Sin tiempo real, cada 20 s.
    const poll = setInterval(() => { if (!live || Date.now() - last >= 120_000) load(); }, 20_000);
    const tick = setInterval(() => setNow(Date.now()), 15_000); // el estado por tiempo avanza solo
    load();
    return () => {
      alive = false;
      clearTimeout(t);
      clearInterval(poll);
      clearInterval(tick);
      supabase.removeChannel(ch);
    };
  }, []);

  const value = useMemo<Fleet>(() => {
    const assets = buildFleet(raw.a, raw.d, raw.al, now);
    return { assets, openAlarms: raw.total, rt, loaded, error, updatedAt, reload: () => loadRef.current() };
  }, [raw, now, rt, loaded, error, updatedAt]);

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}
