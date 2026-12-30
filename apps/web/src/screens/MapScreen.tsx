import { useEffect, useMemo, useRef, useState } from "react";
import maplibregl from "maplibre-gl";
import { Search, Battery, BatteryLow, Satellite, Smartphone, Cpu, X, Route as RouteIcon, ListFilter, RefreshCw, MapPinOff } from "lucide-react";
import { useFleet } from "../lib/fleet";
import { STATE_LABEL, ALARM_LABEL, type FleetAsset, type State } from "../lib/data";
import { ago } from "../lib/telemetry";
import { createMap, fitTo, setMapTheme, showTags, showZones } from "../lib/map";
import { useTheme } from "../lib/theme";
import { href } from "../lib/route";
import { Empty, Signal, StateTag } from "../components/ui";

const FILTERS: (State | "all")[] = ["all", "online", "recent", "offline", "alarm"];

export default function MapScreen({ params }: { params: URLSearchParams }) {
  const { assets, loaded, error, reload, updatedAt } = useFleet();
  const theme = useTheme();
  const mapEl = useRef<HTMLDivElement>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);
  const markers = useRef(new Map<string, maplibregl.Marker>());
  const fitted = useRef(false);
  const [sel, setSel] = useState<string | null>(params.get("asset"));
  const [q, setQ] = useState("");
  const [filter, setFilter] = useState<State | "all">("all");
  const [group, setGroup] = useState("");
  const [panel, setPanel] = useState(true);

  useEffect(() => {
    const map = createMap(mapEl.current!, theme);
    mapRef.current = map;
    showZones(map);
    showTags(map, params.get("tag"));
    return () => { map.remove(); mapRef.current = null; markers.current.clear(); };
  }, []);
  useEffect(() => { if (mapRef.current) setMapTheme(mapRef.current, theme); }, [theme]);

  // Marcadores (DOM): color por estado, pulso si hay alarma abierta.
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    const seen = new Set<string>();
    for (const a of assets) {
      if (a.lat == null || a.lon == null) continue;
      seen.add(a.asset_id);
      let m = markers.current.get(a.asset_id);
      if (!m) {
        const el = document.createElement("button");
        el.type = "button";
        el.addEventListener("click", (e) => { e.stopPropagation(); setSel(a.asset_id); });
        m = new maplibregl.Marker({ element: el }).setLngLat([a.lon, a.lat]).addTo(map);
        markers.current.set(a.asset_id, m);
      }
      const el = m.getElement();
      el.className = `mk mk-${a.state}` + (sel === a.asset_id ? " sel" : "");
      el.setAttribute("aria-label", `${a.name}: ${STATE_LABEL[a.state]}`);
      el.textContent = initials(a.name);
      m.setLngLat([a.lon, a.lat]);
    }
    for (const [id, m] of markers.current) if (!seen.has(id)) { m.remove(); markers.current.delete(id); }
    if (!fitted.current && seen.size && !params.get("tag")) {
      fitted.current = true;
      const focus = sel ? assets.find((a) => a.asset_id === sel && a.lat != null) : null;
      if (focus) map.jumpTo({ center: [focus.lon!, focus.lat!], zoom: 15 });
      else fitTo(map, assets.filter((a) => a.lat != null) as { lat: number; lon: number }[]);
    }
  }, [assets, sel]);

  const groups = useMemo(() => [...new Set(assets.map((a) => a.group_name).filter(Boolean))] as string[], [assets]);
  const counts = useMemo(() => {
    const c: Record<string, number> = { all: assets.length };
    for (const a of assets) c[a.state] = (c[a.state] ?? 0) + 1;
    return c;
  }, [assets]);
  const list = assets.filter((a) =>
    (filter === "all" || a.state === filter) &&
    (!group || a.group_name === group) &&
    (!q || `${a.name} ${a.cargo ?? ""} ${a.group_name ?? ""}`.toLowerCase().includes(q.toLowerCase())));
  const current = assets.find((a) => a.asset_id === sel) ?? null;

  function focus(a: FleetAsset) {
    setSel(a.asset_id);
    if (a.lat != null && a.lon != null) mapRef.current?.flyTo({ center: [a.lon, a.lat], zoom: Math.max(mapRef.current.getZoom(), 15), duration: 700 });
    if (matchMedia("(max-width: 860px)").matches) setPanel(false);
  }

  return (
    <div className={"live" + (panel ? "" : " closed")}>
      <section className="live-panel" aria-label="Activos">
        <div className="lp-head">
          <div className="search">
            <Search size={15} aria-hidden="true" />
            <input type="search" placeholder="Buscar persona, cargo o grupo" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Buscar activo" />
          </div>
          <div className="seg" role="group" aria-label="Filtrar por estado">
            {FILTERS.map((f) => (
              <button key={f} className={filter === f ? "on" : ""} aria-pressed={filter === f} onClick={() => setFilter(f)}>
                {f !== "all" && <Signal state={f} size={11} />}
                {f === "all" ? "Todos" : STATE_LABEL[f]}
                <span className="n">{counts[f] ?? 0}</span>
              </button>
            ))}
          </div>
          {groups.length > 0 && (
            <label className="select">
              <ListFilter size={14} aria-hidden="true" />
              <select value={group} onChange={(e) => setGroup(e.target.value)} aria-label="Filtrar por grupo">
                <option value="">Todos los grupos</option>
                {groups.map((g) => <option key={g}>{g}</option>)}
              </select>
            </label>
          )}
        </div>
        <ul className="alist">
          {error && (
            <li className="inline-err" role="alert">
              No se pudieron cargar los activos: {error}
              <button className="btn sm" onClick={reload}><RefreshCw size={13} /> Reintentar</button>
            </li>
          )}
          {!loaded && Array.from({ length: 6 }, (_, i) => <li key={i} className="row-skel" aria-hidden="true" />)}
          {loaded && !list.length && !error && (
            <li><Empty icon={Search} title={assets.length ? "Ningún activo coincide" : "Todavía no hay activos"}>
              {assets.length ? "Probá con otro estado, grupo o texto." : "Cargá activos y vinculá sus dispositivos en Configuración."}
            </Empty></li>
          )}
          {list.map((a) => <AssetRow key={a.asset_id} a={a} on={sel === a.asset_id} onClick={() => focus(a)} />)}
        </ul>
        <div className="lp-foot">
          <span>{list.length} de {assets.length}</span>
          <span>{updatedAt ? `Actualizado ${new Date(updatedAt).toLocaleTimeString("es-AR", { hourCycle: "h23" })}` : ""}</span>
        </div>
      </section>

      <div className="live-map">
        <div ref={mapEl} className="map" role="region" aria-label="Mapa en vivo" />
        <button className="btn panel-toggle" onClick={() => setPanel(!panel)} aria-expanded={panel}>
          <ListFilter size={15} /> {panel ? "Ocultar lista" : `Activos (${assets.length})`}
        </button>
        {current && <AssetCard a={current} onClose={() => setSel(null)} />}
      </div>
    </div>
  );
}

function initials(n: string) {
  return n.split(/\s+/).map((s) => s[0]).slice(0, 2).join("").toUpperCase();
}

function DeviceBits({ a }: { a: FleetAsset }) {
  const st = a.device?.status ?? {};
  return (
    <span className="bits">
      {typeof st.battery === "number" && (
        <span className={"bit" + (st.battery < 20 ? " low" : "")} title={`Batería ${st.battery}%`}>
          {st.battery < 20 ? <BatteryLow size={13} aria-hidden="true" /> : <Battery size={13} aria-hidden="true" />}{Math.round(st.battery)}%
        </span>
      )}
      {typeof st.gps === "boolean" && (
        <span className={"bit" + (st.gps ? "" : " low")} title={st.gps ? "GPS encendido" : "GPS apagado"}>
          <Satellite size={13} aria-hidden="true" />{st.gps ? "GPS" : "Sin GPS"}
        </span>
      )}
    </span>
  );
}

function AssetRow({ a, on, onClick }: { a: FleetAsset; on: boolean; onClick: () => void }) {
  return (
    <li>
      <button className={`arow r-${a.state}` + (on ? " on" : "")} onClick={onClick} aria-current={on ? "true" : undefined}>
        <span className="arow-top">
          <b className="nm">{a.name}</b>
          <span className="spd num">{a.speed != null ? `${Math.round(a.speed)} km/h` : ""}</span>
        </span>
        <span className="arow-bot">
          <StateTag state={a.state} />
          <span className="ago">{ago(a.lastSeen)}</span>
          <DeviceBits a={a} />
        </span>
        {a.lat == null && <span className="nopos"><MapPinOff size={12} aria-hidden="true" /> Sin posición</span>}
      </button>
    </li>
  );
}

function AssetCard({ a, onClose }: { a: FleetAsset; onClose: () => void }) {
  const d = a.device;
  return (
    <aside className="card asset-card" aria-label={`Ficha de ${a.name}`}>
      <header>
        <div>
          <h2>{a.name}</h2>
          <p className="sub">{[a.cargo, a.group_name].filter(Boolean).join(" · ") || "Sin cargo ni grupo"}</p>
        </div>
        <button className="icon-btn" onClick={onClose} aria-label="Cerrar ficha"><X size={16} /></button>
      </header>
      {a.alarmType && <div className="alarm-strip">Alarma abierta: {ALARM_LABEL[a.alarmType] ?? a.alarmType}</div>}
      <dl className="facts">
        <div><dt>Estado</dt><dd><StateTag state={a.state} /></dd></div>
        <div><dt>Último reporte</dt><dd>{ago(a.lastSeen)}<small className="num">{a.lastSeen ? new Date(a.lastSeen).toLocaleString("es-AR", { hourCycle: "h23" }) : ""}</small></dd></div>
        <div><dt>Posición</dt><dd className="num">{a.lat != null ? `${a.lat.toFixed(5)}, ${a.lon!.toFixed(5)}` : "Sin posición"}</dd></div>
        <div><dt>Velocidad</dt><dd className="num">{a.speed != null ? `${Math.round(a.speed)} km/h` : "—"}</dd></div>
        <div><dt>Batería / GPS</dt><dd>{d && Object.keys(d.status ?? {}).length ? <DeviceBits a={a} /> : "Sin datos de estado"}</dd></div>
        <div><dt>Dispositivo</dt><dd>
          {d ? <span className="dev">{d.kind === "app" ? <Smartphone size={13} aria-hidden="true" /> : <Cpu size={13} aria-hidden="true" />}
            {d.kind === "app" ? "App" : "Tracker"} {d.model ? `· ${d.model}` : ""}</span> : "Sin dispositivo vinculado"}
        </dd></div>
      </dl>
      <a className="btn primary block" href={href("recorridos", { asset: a.asset_id, r: "hoy" })}>
        <RouteIcon size={15} aria-hidden="true" /> Ver recorrido de hoy
      </a>
    </aside>
  );
}
