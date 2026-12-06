import { useEffect, useMemo, useRef, useState } from "react";
import maplibregl, { type GeoJSONSource } from "maplibre-gl";
import { Download, Play, Pause, Route as RouteIcon, AlertTriangle, Activity, RefreshCw } from "lucide-react";
import { supabase } from "../lib/supabase";
import { useFleet } from "../lib/fleet";
import { EVENT_LABEL } from "../lib/data";
import { summarizeTrack, toCsv, fmtDuration, type TrackPoint } from "../lib/telemetry";
import { createMap, fitTo, setMapTheme, showZones, styleReady } from "../lib/map";
import { useTheme } from "../lib/theme";
import { href } from "../lib/route";
import { Empty, PageHead } from "../components/ui";

type Preset = "hora" | "hoy" | "ayer" | "7d" | "custom";
const PRESETS: { k: Preset; label: string }[] = [
  { k: "hora", label: "Última hora" }, { k: "hoy", label: "Hoy" }, { k: "ayer", label: "Ayer" },
  { k: "7d", label: "7 días" }, { k: "custom", label: "Personalizado" },
];
type Ev = { id: number; type: string; ts: string; payload: { geozone?: string } | null };

const MAX_POINTS = 20000;
// Rampa de velocidad (km/h): detenido → caminando/urbano → ruta → exceso.
const SPEED_STOPS: [number, string][] = [[0, "#7f8ea3"], [8, "#5b8cff"], [40, "#22c3a6"], [80, "#f2b13c"], [110, "#ff4d5e"]];

const startOfDay = (d = new Date()) => new Date(d.getFullYear(), d.getMonth(), d.getDate());
const localInput = (d: Date) => new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16);

function rangeOf(p: Preset, from: string, to: string): [Date, Date] {
  const now = new Date();
  if (p === "hora") return [new Date(now.getTime() - 3600_000), now];
  if (p === "hoy") return [startOfDay(), now];
  if (p === "ayer") { const t = startOfDay(); return [new Date(t.getTime() - 86400_000), t]; }
  if (p === "7d") return [new Date(now.getTime() - 7 * 86400_000), now];
  return [new Date(from), new Date(to)];
}

const hhmm = (ts: string) => new Date(ts).toLocaleTimeString("es-AR", { hourCycle: "h23", hour: "2-digit", minute: "2-digit", second: "2-digit" });
const dayTime = (ts: string) => new Date(ts).toLocaleString("es-AR", { hourCycle: "h23", day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" });

export default function TracksScreen({ params }: { params: URLSearchParams }) {
  const { assets } = useFleet();
  const theme = useTheme();
  const [asset, setAsset] = useState(params.get("asset") ?? "");
  const [preset, setPreset] = useState<Preset>((params.get("r") as Preset) || "hoy");
  const [from, setFrom] = useState(localInput(startOfDay()));
  const [to, setTo] = useState(localInput(new Date()));
  const [pts, setPts] = useState<TrackPoint[] | null>(null);
  const [events, setEvents] = useState<Ev[]>([]);
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);
  const [idx, setIdx] = useState(0);
  const [playing, setPlaying] = useState(false);
  const [nonce, setNonce] = useState(0);

  const mapEl = useRef<HTMLDivElement>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);
  const ptsRef = useRef<TrackPoint[]>([]);
  const marks = useRef<{ a?: maplibregl.Marker; b?: maplibregl.Marker; cur?: maplibregl.Marker }>({});

  // Sin activo elegido: tomar el que reportó último.
  useEffect(() => { if (!asset && assets.length) setAsset(assets[0].asset_id); }, [assets, asset]);

  const customBad = preset === "custom" && !(new Date(from) < new Date(to));

  // Consulta
  useEffect(() => {
    if (!asset || customBad) return;
    let alive = true;
    const [f, t] = rangeOf(preset, from, to);
    setBusy(true); setErr(null); setPlaying(false);
    Promise.all([
      supabase.rpc("asset_track", { p_asset: asset, p_from: f.toISOString(), p_to: t.toISOString() }),
      supabase.from("event").select("id,type,ts,payload").eq("asset_id", asset)
        .gte("ts", f.toISOString()).lte("ts", t.toISOString()).order("ts").limit(500),
    ]).then(([tr, ev]) => {
      if (!alive) return;
      if (tr.error) setErr(tr.error.message);
      const p = (tr.data ?? []) as TrackPoint[];
      setPts(p); setIdx(p.length ? p.length - 1 : 0);
      setEvents((ev.data ?? []) as Ev[]);
      setBusy(false);
    });
    return () => { alive = false; };
  }, [asset, preset, from, to, customBad, nonce]);

  const sum = useMemo(() => summarizeTrack(pts ?? []), [pts]);

  // Mapa
  useEffect(() => {
    const map = createMap(mapEl.current!, theme);
    mapRef.current = map;
    map.on("style.load", () => draw(map, ptsRef.current, sum5(ptsRef.current)));
    showZones(map, "trk-casing");
    return () => { map.remove(); mapRef.current = null; marks.current = {}; };
  }, []);
  useEffect(() => { if (mapRef.current) setMapTheme(mapRef.current, theme); }, [theme]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map || !pts) return;
    ptsRef.current = pts;
    if (styleReady(map)) draw(map, pts, sum.gaps.map((g) => g.index));
    const m = marks.current;
    m.a?.remove(); m.b?.remove(); m.a = m.b = undefined;
    if (pts.length) {
      m.a = pin("A", "Inicio", pts[0]).addTo(map);
      if (pts.length > 1) m.b = pin("B", "Fin", pts[pts.length - 1]).addTo(map);
      fitTo(map, pts, 16);
    }
  }, [pts, sum]);

  // Cursor de reproducción
  useEffect(() => {
    const map = mapRef.current;
    const p = pts?.[idx];
    if (!map || !p) { marks.current.cur?.remove(); marks.current.cur = undefined; return; }
    if (!marks.current.cur) {
      const el = document.createElement("div");
      el.className = "mk-cur";
      marks.current.cur = new maplibregl.Marker({ element: el });
    }
    marks.current.cur.setLngLat([p.lon, p.lat]).addTo(map);
    if (playing && !map.getBounds().contains([p.lon, p.lat])) map.panTo([p.lon, p.lat]);
  }, [idx, pts, playing]);

  useEffect(() => {
    if (!playing || !pts?.length) return;
    const step = Math.max(1, Math.round(pts.length / 400)); // ~20 s para cualquier recorrido
    const t = setInterval(() => setIdx((i) => {
      if (i + step >= pts.length - 1) { setPlaying(false); return pts.length - 1; }
      return i + step;
    }), 50);
    return () => clearInterval(t);
  }, [playing, pts]);

  function seekTs(ts: string) {
    if (!pts?.length) return;
    const t = new Date(ts).getTime();
    let best = 0;
    for (let i = 0; i < pts.length; i++) if (Math.abs(new Date(pts[i].ts).getTime() - t) < Math.abs(new Date(pts[best].ts).getTime() - t)) best = i;
    setPlaying(false); setIdx(best);
    mapRef.current?.flyTo({ center: [pts[best].lon, pts[best].lat], zoom: 16, duration: 600 });
  }

  function exportCsv() {
    const a = document.createElement("a");
    a.href = URL.createObjectURL(new Blob([toCsv(pts ?? [])], { type: "text/csv" }));
    const name = assets.find((x) => x.asset_id === asset)?.name ?? "activo";
    a.download = `recorrido-${name.replace(/\W+/g, "_")}-${new Date().toISOString().slice(0, 10)}.csv`;
    a.click();
    URL.revokeObjectURL(a.href);
  }

  const cur = pts?.[idx];
  const empty = pts && !pts.length && !busy;

  return (
    <div className="tracks">
      <PageHead title="Recorridos" sub="Qué hizo un activo en un rango y cómo llegaron sus datos.">
        <button className="btn" onClick={exportCsv} disabled={!pts?.length}><Download size={15} /> Exportar CSV</button>
      </PageHead>

      <div className="toolbar" role="group" aria-label="Consulta de recorrido">
        <label className="field">
          <span>Activo</span>
          <select value={asset} onChange={(e) => setAsset(e.target.value)}>
            {!assets.length && <option value="">Sin activos</option>}
            {[...assets].sort((x, y) => x.name.localeCompare(y.name)).map((a) => <option key={a.asset_id} value={a.asset_id}>{a.name}</option>)}
          </select>
        </label>
        <div className="seg" role="group" aria-label="Rango">
          {PRESETS.map((p) => (
            <button key={p.k} className={preset === p.k ? "on" : ""} aria-pressed={preset === p.k} onClick={() => setPreset(p.k)}>{p.label}</button>
          ))}
        </div>
        {preset === "custom" && (
          <>
            <label className="field"><span>Desde</span><input type="datetime-local" value={from} onChange={(e) => setFrom(e.target.value)} /></label>
            <label className="field"><span>Hasta</span><input type="datetime-local" value={to} onChange={(e) => setTo(e.target.value)} /></label>
          </>
        )}
        <button className="icon-btn" onClick={() => setNonce(nonce + 1)} aria-label="Volver a consultar" title="Volver a consultar"><RefreshCw size={15} /></button>
        {busy && <span className="muted" role="status">Consultando…</span>}
      </div>
      {customBad && <div className="inline-err" role="alert">“Desde” tiene que ser anterior a “Hasta”. El rango máximo es de 7 días.</div>}
      {err && <div className="inline-err" role="alert">No se pudo consultar el recorrido: {err}</div>}

      <div className="tracks-body">
        <div className="tracks-map">
          <div ref={mapEl} className="map" role="region" aria-label="Mapa del recorrido" />
          {empty && (
            <div className="map-empty">
              <Empty icon={RouteIcon} title="Sin posiciones en este rango">
                Este activo no envió posiciones entre esas fechas. Revisá en <a href={href("diagnostico")}>Diagnóstico</a> si el equipo está mandando lotes al colector.
              </Empty>
            </div>
          )}
          {!!pts?.length && (
            <div className="legend" aria-label="Color por velocidad">
              {SPEED_STOPS.map(([v, c]) => <span key={v}><i style={{ background: c }} />{v}</span>)}
              <span className="muted">km/h</span>
              {sum.gaps.length > 0 && <span><i className="dash" />hueco</span>}
            </div>
          )}
          {!!pts?.length && (
            <div className="player">
              <button className="icon-btn solid" onClick={() => { if (idx >= pts.length - 1) setIdx(0); setPlaying(!playing); }}
                      aria-label={playing ? "Pausar" : "Reproducir recorrido"}>
                {playing ? <Pause size={16} /> : <Play size={16} />}
              </button>
              <input type="range" min={0} max={pts.length - 1} value={idx} aria-label="Momento del recorrido"
                     aria-valuetext={cur ? dayTime(cur.ts) : undefined}
                     onChange={(e) => { setPlaying(false); setIdx(+e.target.value); }} />
              <span className="player-t num">{cur && dayTime(cur.ts)}<small>{cur?.speed != null ? ` · ${Math.round(cur.speed)} km/h` : ""}</small></span>
            </div>
          )}
        </div>

        <aside className="tracks-side" aria-label="Calidad de datos">
          <section>
            <h2>Calidad de datos</h2>
            {pts?.length && sum.count >= MAX_POINTS && (
              <p className="warn-note"><AlertTriangle size={14} /> Se alcanzó el máximo de {MAX_POINTS.toLocaleString("es-AR")} puntos: acotá el rango para ver todo.</p>
            )}
            <dl className="stats">
              <div><dt>Puntos recibidos</dt><dd className="num">{sum.count.toLocaleString("es-AR")}</dd></div>
              <div><dt>Intervalo medio</dt><dd className="num">{fmtDuration(sum.meanIntervalS)}</dd></div>
              <div><dt>Intervalo mediano</dt><dd className="num">{fmtDuration(sum.medianIntervalS)}</dd></div>
              <div><dt>Huecos &gt; 5 min</dt><dd className={"num" + (sum.gaps.length ? " bad" : "")}>{sum.gaps.length}</dd></div>
              <div><dt>Distancia</dt><dd className="num">{sum.distanceKm.toLocaleString("es-AR", { maximumFractionDigits: 2 })} km</dd></div>
              <div><dt>Duración</dt><dd className="num">{fmtDuration(sum.durationS)}</dd></div>
              <div><dt>Vel. máxima</dt><dd className="num">{sum.maxSpeed != null ? `${Math.round(sum.maxSpeed)} km/h` : "—"}</dd></div>
              <div><dt>Vel. promedio</dt><dd className="num">{sum.avgSpeed != null ? `${Math.round(sum.avgSpeed)} km/h` : "—"}</dd></div>
            </dl>
          </section>

          <section>
            <h2>Huecos <span className="count">{sum.gaps.length}</span></h2>
            {!sum.gaps.length ? <p className="muted">{pts?.length ? "Sin cortes de más de 5 minutos." : "—"}</p> : (
              <ul className="clist">
                {sum.gaps.map((g) => (
                  <li key={g.from}>
                    <button onClick={() => seekTs(g.from)}>
                      <span className="num">{hhmm(g.from)} → {hhmm(g.to)}</span>
                      <b className="num">{fmtDuration(g.seconds)}</b>
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </section>

          <section>
            <h2>Eventos <span className="count">{events.length}</span></h2>
            {!events.length ? <p className="muted">Sin eventos en el rango.</p> : (
              <ul className="clist">
                {events.map((e) => (
                  <li key={e.id}>
                    <button onClick={() => seekTs(e.ts)} className={e.type === "panic" ? "ev-panic" : ""}>
                      <span>{EVENT_LABEL[e.type] ?? e.type}{e.payload?.geozone ? ` · ${e.payload.geozone}` : ""}</span>
                      <span className="num muted">{dayTime(e.ts)}</span>
                    </button>
                  </li>
                ))}
              </ul>
            )}
          </section>
          {!asset && <Empty icon={Activity} title="Elegí un activo">El recorrido se dibuja apenas elijas a quién mirar.</Empty>}
        </aside>
      </div>
    </div>
  );
}

const sum5 = (p: TrackPoint[]) => summarizeTrack(p).gaps.map((g) => g.index);

function pin(letter: string, label: string, p: TrackPoint) {
  const el = document.createElement("div");
  el.className = `mk-pin mk-pin-${letter.toLowerCase()}`;
  el.textContent = letter;
  el.title = `${label}: ${new Date(p.ts).toLocaleString("es-AR", { hourCycle: "h23" })}`;
  return new maplibregl.Marker({ element: el }).setLngLat([p.lon, p.lat]);
}

/** Un segmento por par de puntos: color por velocidad y punteado si es un hueco. */
function draw(map: maplibregl.Map, pts: TrackPoint[], gapIdx: number[]) {
  const gaps = new Set(gapIdx);
  const data: GeoJSON.FeatureCollection = {
    type: "FeatureCollection",
    features: pts.slice(1).map((p, i) => ({
      type: "Feature",
      properties: { speed: p.speed ?? 0, gap: gaps.has(i) },
      geometry: { type: "LineString", coordinates: [[pts[i].lon, pts[i].lat], [p.lon, p.lat]] },
    })),
  };
  const src = map.getSource("trk") as GeoJSONSource | undefined;
  if (src) { src.setData(data); return; }
  map.addSource("trk", { type: "geojson", data });
  map.addLayer({
    id: "trk-casing", type: "line", source: "trk", filter: ["!", ["get", "gap"]],
    layout: { "line-cap": "round", "line-join": "round" },
    paint: { "line-color": "#06121a", "line-width": 7, "line-opacity": 0.35 },
  });
  map.addLayer({
    id: "trk-line", type: "line", source: "trk", filter: ["!", ["get", "gap"]],
    layout: { "line-cap": "round", "line-join": "round" },
    paint: {
      "line-width": 4,
      "line-color": ["interpolate", ["linear"], ["get", "speed"], ...SPEED_STOPS.flat()] as unknown as string,
    },
  });
  map.addLayer({
    id: "trk-gap", type: "line", source: "trk", filter: ["get", "gap"],
    paint: { "line-color": "#ff4d5e", "line-width": 2.5, "line-dasharray": [1.5, 1.5] },
  });
}
