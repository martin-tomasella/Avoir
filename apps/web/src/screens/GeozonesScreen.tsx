import { useEffect, useMemo, useRef, useState } from "react";
import maplibregl, { type MapMouseEvent } from "maplibre-gl";
import { Hexagon, Plus, Undo2, Check, X, Trash2, Lock, PenLine, RefreshCw } from "lucide-react";
import { supabase } from "../lib/supabase";
import { canConfig, errText, useMe } from "../lib/me";
import { cssVar, fetchGeo, setGeo, useMapView, type FC } from "../lib/map";
import { polygonWkt, selfIntersects, type LonLat } from "../lib/geo";
import { Empty } from "../components/ui";

type Alarm = "none" | "enter" | "exit" | "both";
const RULES: [Alarm, string][] = [["none", "Sin alarma"], ["enter", "Al entrar"], ["exit", "Al salir"], ["both", "Entrar y salir"]];
const RULE_LABEL = Object.fromEntries(RULES) as Record<Alarm, string>;
type Zone = { id: string; name: string; active: boolean; rules: Record<string, unknown>; geometry: GeoJSON.Geometry };
type Draft = { id?: string; name: string; alarm: Alarm; active: boolean; rules: Record<string, unknown>; pts: LonLat[] | null; closed: boolean };

const alarmOf = (r: Record<string, unknown>): Alarm => (["enter", "exit", "both"].includes(r?.alarm as string) ? (r.alarm as Alarm) : "none");

function coordsOf(g: GeoJSON.Geometry): LonLat[] {
  if (g.type === "Polygon") return g.coordinates.flat() as LonLat[];
  if (g.type === "MultiPolygon") return g.coordinates.flat(2) as LonLat[];
  return [];
}

export default function GeozonesScreen() {
  const me = useMe();
  const edit = canConfig(me.role);
  const { el, map, styled } = useMapView();
  const [fc, setFc] = useState<FC | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [sel, setSel] = useState<string | null>(null);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [busy, setBusy] = useState(false);
  const drawing = !!draft?.pts && !draft.closed;
  const live = useRef({ drawing, setDraft, setSel });
  live.current = { drawing, setDraft, setSel };

  const load = () => fetchGeo("geozones_geojson").then(setFc, (e) => { setErr(errText(e) ?? "No se pudieron leer las geozonas"); setFc({ type: "FeatureCollection", features: [] }); });
  useEffect(() => { load(); }, []);

  const zones: Zone[] = useMemo(() => (fc?.features ?? []).map((f) => ({ ...(f.properties as Omit<Zone, "geometry">), geometry: f.geometry })), [fc]);

  // Clicks: con dibujo en curso agregan vértices; si no, eligen la zona.
  useEffect(() => {
    if (!map) return;
    const onClick = (e: MapMouseEvent) => {
      const c = live.current;
      if (c.drawing) {
        const { lng, lat } = e.lngLat.wrap();
        c.setDraft((d) => d && d.pts ? { ...d, pts: [...d.pts, [lng, lat]] } : d);
        return;
      }
      const f = map.getLayer("gz-fill") ? map.queryRenderedFeatures(e.point, { layers: ["gz-fill"] })[0] : undefined;
      if (f) c.setSel(f.properties.id as string);
    };
    map.on("click", onClick);
    return () => { map.off("click", onClick); };
  }, [map]);

  // Capas: zonas guardadas y borrador.
  useEffect(() => {
    if (!map || !styled || !fc) return;
    const accent = cssVar("--accent"), faint = cssVar("--faint");
    setGeo(map, "gz", { ...fc, features: fc.features.map((f) => ({ ...f, properties: { ...f.properties, sel: f.properties?.id === sel } })) }, [
      { id: "gz-fill", type: "fill", source: "gz", paint: { "fill-color": ["case", ["get", "active"], accent, faint], "fill-opacity": ["case", ["get", "sel"], 0.24, 0.1] } },
      { id: "gz-line", type: "line", source: "gz", filter: ["get", "active"], paint: { "line-color": accent, "line-width": ["case", ["get", "sel"], 3, 1.5] } },
      { id: "gz-line-off", type: "line", source: "gz", filter: ["!", ["get", "active"]], paint: { "line-color": faint, "line-width": ["case", ["get", "sel"], 3, 1.5], "line-dasharray": [2, 2] } },
    ]);
  }, [map, styled, fc, sel]);

  useEffect(() => {
    if (!map || !styled) return;
    const pts = draft?.pts ?? [];
    const feats: GeoJSON.Feature[] = pts.map((p, i) => ({ type: "Feature", properties: { first: i === 0 }, geometry: { type: "Point", coordinates: p } }));
    if (pts.length >= 2) feats.push({
      type: "Feature", properties: {},
      geometry: draft!.closed ? { type: "Polygon", coordinates: [[...pts, pts[0]]] } : { type: "LineString", coordinates: pts },
    });
    const c = cssVar("--recent");
    setGeo(map, "draft", { type: "FeatureCollection", features: feats }, [
      { id: "draft-fill", type: "fill", source: "draft", filter: ["==", ["geometry-type"], "Polygon"], paint: { "fill-color": c, "fill-opacity": 0.18 } },
      { id: "draft-line", type: "line", source: "draft", filter: ["!=", ["geometry-type"], "Point"], paint: { "line-color": c, "line-width": 2.5, "line-dasharray": [2, 1.5] } },
      { id: "draft-pt", type: "circle", source: "draft", filter: ["==", ["geometry-type"], "Point"], paint: { "circle-radius": ["case", ["get", "first"], 6, 4.5], "circle-color": c, "circle-stroke-color": "#fff", "circle-stroke-width": 2 } },
    ]);
  }, [map, styled, draft?.pts, draft?.closed]);

  function focus(z: Zone) {
    setSel(z.id);
    const pts = coordsOf(z.geometry);
    if (map && pts.length) {
      const b = new maplibregl.LngLatBounds();
      pts.forEach((p) => b.extend(p));
      map.fitBounds(b, { padding: 80, maxZoom: 17, duration: 600 });
    }
  }

  function open(z: Zone) {
    focus(z);
    setErr(null);
    setDraft(edit ? { id: z.id, name: z.name, alarm: alarmOf(z.rules), active: z.active, rules: z.rules ?? {}, pts: null, closed: false } : null);
  }

  const bow = !!draft?.pts && draft.pts.length >= 4 && selfIntersects(draft.pts);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    if (!draft) return;
    const { alarm: _old, ...rest } = draft.rules;
    const body = {
      name: draft.name.trim(), active: draft.active,
      rules: { ...rest, ...(draft.alarm !== "none" ? { alarm: draft.alarm } : {}) },
      ...(draft.pts && draft.closed ? { geom: polygonWkt(draft.pts) } : {}),
    };
    setBusy(true);
    const { error } = draft.id
      ? await supabase.from("geozone").update(body).eq("id", draft.id)
      : await supabase.from("geozone").insert({ ...body, geom: body.geom!, company_id: me.company_id! });
    setBusy(false);
    if (error) return setErr(errText(error));
    setDraft(null);
    load();
  }

  async function del() {
    if (!draft?.id || !confirm(`¿Borrar la geozona “${draft.name}”? Se pierde su historial de entradas y salidas.`)) return;
    const { error } = await supabase.from("geozone").delete().eq("id", draft.id);
    if (error) return setErr(errText(error));
    setDraft(null); setSel(null); load();
  }

  const needsGeom = !draft?.id && !(draft?.pts && draft.closed);
  const valid = !!draft?.name.trim() && !needsGeom && !bow && !drawing;

  return (
    <div className="mw">
      <aside className="mw-side" aria-label="Geozonas">
        <div className="mw-head">
          <div><h1>Geozonas</h1><p className="sub">Zonas del mapa que generan eventos y, si querés, alarmas al entrar o salir.</p></div>
          {edit && !draft && <button className="btn primary" onClick={() => { setSel(null); setErr(null); setDraft({ name: "", alarm: "none", active: true, rules: {}, pts: [], closed: false }); }}><Plus size={15} /> Nueva geozona</button>}
          {!edit && me.role && <p className="ro-note"><Lock size={14} aria-hidden="true" /> Solo lectura.</p>}
        </div>
        {err && <div className="inline-err" role="alert" style={{ margin: "var(--s3)" }}>{err}</div>}
        <div className="mw-body">
          {draft ? (
            <form className="form" onSubmit={save}>
              <h2 style={{ fontSize: "var(--t-lg)" }}>{draft.id ? "Editar geozona" : "Nueva geozona"}</h2>
              {needsGeom && !drawing && <p className="hint">Dibujá la zona en el mapa.</p>}
              {drawing && <p className="ro-note"><PenLine size={14} aria-hidden="true" /> Tocá el mapa para marcar cada esquina; después “Cerrar polígono”.</p>}
              {bow && <p className="field-err" role="alert">Los lados se cruzan. Deshacé puntos hasta que la zona no forme un “moño”.</p>}
              <label className="field"><span>Nombre</span><input value={draft.name} onChange={(e) => setDraft({ ...draft, name: e.target.value })} maxLength={80} required placeholder="Ej.: Planta Pilar" /></label>
              <div className="field"><span>Alarma</span>
                <div className="seg" role="radiogroup" aria-label="Alarma">
                  {RULES.map(([k, l]) => <button type="button" key={k} role="radio" aria-checked={draft.alarm === k} className={draft.alarm === k ? "on" : ""} onClick={() => setDraft({ ...draft, alarm: k })}>{l}</button>)}
                </div>
                <span className="hint">Las entradas y salidas siempre quedan registradas como eventos.</span>
              </div>
              <label className="chk"><input type="checkbox" checked={draft.active} onChange={(e) => setDraft({ ...draft, active: e.target.checked })} /> Activa <span className="hint">· las inactivas no se evalúan</span></label>
              {!draft.pts && <button type="button" className="btn" onClick={() => setDraft({ ...draft, pts: [], closed: false })}><PenLine size={15} /> {draft.id ? "Redibujar la zona" : "Dibujar la zona"}</button>}
              <div className="actions">
                <button className="btn primary" disabled={busy || !valid}>{busy ? "Guardando…" : draft.id ? "Guardar cambios" : "Crear geozona"}</button>
                <button type="button" className="btn ghost" onClick={() => { setDraft(null); setErr(null); }}>Cancelar</button>
                <span className="sp" />
                {draft.id && <button type="button" className="icon-btn" onClick={del} aria-label="Borrar geozona" title="Borrar geozona"><Trash2 size={16} /></button>}
              </div>
            </form>
          ) : !fc ? <div className="row-skel" /> : !zones.length ? (
            <Empty icon={Hexagon} title="Sin geozonas">{edit ? "Creá una con “Nueva geozona” y dibujala sobre el mapa." : "Un administrador puede crearlas."}</Empty>
          ) : (
            <ul className="mw-list">
              {zones.map((z) => (
                <li key={z.id}>
                  <button className={"mw-row" + (sel === z.id ? " on" : "")} onClick={() => open(z)}>
                    <b>{z.name}</b>
                    <span className={"tag " + (z.active ? "t-accent" : "t-off")}>{z.active ? "Activa" : "Inactiva"}</span>
                    <small>Alarma: {RULE_LABEL[alarmOf(z.rules)].toLowerCase()}</small>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      </aside>
      <div className={"mw-map" + (drawing ? " drawing" : "")}>
        <div ref={el} className="map" role="region" aria-label="Mapa de geozonas" />
        {draft?.pts && (
          <div className="mw-tools" role="toolbar" aria-label="Dibujo">
            <span className="num">{draft.pts.length} {draft.pts.length === 1 ? "punto" : "puntos"}</span>
            {drawing ? <>
              <button className="btn sm" disabled={!draft.pts.length} onClick={() => setDraft({ ...draft, pts: draft.pts!.slice(0, -1) })}><Undo2 size={14} /> Deshacer punto</button>
              <button className="btn sm primary" disabled={draft.pts.length < 3} onClick={() => setDraft({ ...draft, closed: true })}><Check size={14} /> Cerrar polígono</button>
            </> : <button className="btn sm" onClick={() => setDraft({ ...draft, pts: [], closed: false })}><RefreshCw size={14} /> Empezar de nuevo</button>}
            <button className="btn sm ghost" onClick={() => setDraft({ ...draft, pts: null, closed: false })} aria-label="Descartar dibujo"><X size={14} /></button>
          </div>
        )}
      </div>
    </div>
  );
}
