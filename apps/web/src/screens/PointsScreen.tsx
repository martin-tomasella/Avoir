import { useEffect, useMemo, useRef, useState } from "react";
import type { MapMouseEvent } from "maplibre-gl";
import { MapPin, Plus, Trash2, Lock, MousePointerClick } from "lucide-react";
import { supabase } from "../lib/supabase";
import { canConfig, errText, useMe } from "../lib/me";
import { cssVar, fetchGeo, setGeo, useMapView, type FC } from "../lib/map";
import { circleRing, pointWkt, type LonLat } from "../lib/geo";
import { Empty } from "../components/ui";

const CP_TYPES: [string, string][] = [["cliente", "Cliente"], ["sede", "Sede"], ["poi", "Punto de interés"], ["control", "Punto de control"]];
const TYPE_LABEL = Object.fromEntries(CP_TYPES) as Record<string, string>;
type Point = { id: string; name: string; type: string | null; radius_m: number; at: LonLat };
type Draft = { id?: string; name: string; type: string; radius: string; at: LonLat | null };

function rings(list: { at: LonLat; radius_m: number; id?: string; sel?: boolean }[]): FC {
  return {
    type: "FeatureCollection",
    features: list.flatMap((p) => [
      { type: "Feature", properties: { id: p.id, sel: !!p.sel }, geometry: { type: "Polygon", coordinates: [circleRing(p.at, p.radius_m)] } },
      { type: "Feature", properties: { id: p.id, sel: !!p.sel }, geometry: { type: "Point", coordinates: p.at } },
    ] as GeoJSON.Feature[]),
  };
}

export default function PointsScreen() {
  const me = useMe();
  const edit = canConfig(me.role);
  const { el, map, styled } = useMapView();
  const [fc, setFc] = useState<FC | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [draft, setDraft] = useState<Draft | null>(null);
  const [sel, setSel] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const live = useRef({ draft, setDraft, setSel });
  live.current = { draft, setDraft, setSel };

  const load = () => fetchGeo("control_points_geojson").then(setFc, (e) => { setErr(errText(e) ?? "No se pudieron leer los puntos"); setFc({ type: "FeatureCollection", features: [] }); });
  useEffect(() => { load(); }, []);

  const points: Point[] = useMemo(() => (fc?.features ?? []).map((f) => ({
    ...(f.properties as Omit<Point, "at">), at: (f.geometry as GeoJSON.Point).coordinates as LonLat,
  })), [fc]);

  useEffect(() => {
    if (!map) return;
    const onClick = (e: MapMouseEvent) => {
      const c = live.current;
      if (c.draft) {
        const { lng, lat } = e.lngLat.wrap();
        c.setDraft({ ...c.draft, at: [lng, lat] });
        return;
      }
      const f = map.getLayer("cp-dot") ? map.queryRenderedFeatures(e.point, { layers: ["cp-dot", "cp-area"] })[0] : undefined;
      if (f) c.setSel(f.properties.id as string);
    };
    map.on("click", onClick);
    return () => { map.off("click", onClick); };
  }, [map]);

  const radius = Number(draft?.radius);
  const radiusOk = Number.isInteger(radius) && radius >= 10 && radius <= 5000;

  useEffect(() => {
    if (!map || !styled || !fc) return;
    const accent = cssVar("--accent");
    const others = points.filter((p) => p.id !== draft?.id).map((p) => ({ ...p, sel: p.id === sel }));
    setGeo(map, "cp", rings(others), [
      { id: "cp-area", type: "fill", source: "cp", filter: ["==", ["geometry-type"], "Polygon"], paint: { "fill-color": accent, "fill-opacity": ["case", ["get", "sel"], 0.22, 0.1] } },
      { id: "cp-ring", type: "line", source: "cp", filter: ["==", ["geometry-type"], "Polygon"], paint: { "line-color": accent, "line-width": ["case", ["get", "sel"], 2.5, 1.2] } },
      { id: "cp-dot", type: "circle", source: "cp", filter: ["==", ["geometry-type"], "Point"], paint: { "circle-radius": 5, "circle-color": accent, "circle-stroke-color": "#fff", "circle-stroke-width": 2 } },
    ]);
    const c = cssVar("--recent");
    setGeo(map, "cpd", rings(draft?.at ? [{ at: draft.at, radius_m: radiusOk ? radius : 80 }] : []), [
      { id: "cpd-area", type: "fill", source: "cpd", filter: ["==", ["geometry-type"], "Polygon"], paint: { "fill-color": c, "fill-opacity": 0.2 } },
      { id: "cpd-ring", type: "line", source: "cpd", filter: ["==", ["geometry-type"], "Polygon"], paint: { "line-color": c, "line-width": 2, "line-dasharray": [2, 1.5] } },
      { id: "cpd-dot", type: "circle", source: "cpd", filter: ["==", ["geometry-type"], "Point"], paint: { "circle-radius": 6, "circle-color": c, "circle-stroke-color": "#fff", "circle-stroke-width": 2 } },
    ]);
  }, [map, styled, fc, sel, draft?.id, draft?.at, radius, radiusOk]);

  function open(p: Point) {
    setSel(p.id);
    setErr(null);
    map?.flyTo({ center: p.at, zoom: Math.max(map.getZoom(), 16), duration: 600 });
    if (edit) setDraft({ id: p.id, name: p.name, type: p.type ?? "control", radius: String(p.radius_m), at: p.at });
  }

  async function save(e: React.FormEvent) {
    e.preventDefault();
    if (!draft?.at) return;
    const body = { name: draft.name.trim(), type: draft.type, radius_m: radius, geom: pointWkt(draft.at) };
    setBusy(true);
    const { error } = draft.id
      ? await supabase.from("control_point").update(body).eq("id", draft.id)
      : await supabase.from("control_point").insert({ ...body, company_id: me.company_id! });
    setBusy(false);
    if (error) return setErr(errText(error));
    setDraft(null);
    load();
  }

  async function del() {
    if (!draft?.id || !confirm(`¿Borrar “${draft.name}”? Las tareas que lo usan quedan sin lugar.`)) return;
    const { error } = await supabase.from("control_point").delete().eq("id", draft.id);
    if (error) return setErr(errText(error));
    setDraft(null); setSel(null); load();
  }

  return (
    <div className="mw">
      <aside className="mw-side" aria-label="Puntos de control">
        <div className="mw-head">
          <div><h1>Puntos de control</h1><p className="sub">Clientes, sedes y puntos de ronda con su radio de llegada.</p></div>
          {edit && !draft && <button className="btn primary" onClick={() => { setSel(null); setErr(null); setDraft({ name: "", type: "control", radius: "80", at: null }); }}><Plus size={15} /> Nuevo punto</button>}
          {!edit && me.role && <p className="ro-note"><Lock size={14} aria-hidden="true" /> Solo lectura.</p>}
        </div>
        {err && <div className="inline-err" role="alert" style={{ margin: "var(--s3)" }}>{err}</div>}
        <div className="mw-body">
          {draft ? (
            <form className="form" onSubmit={save}>
              <h2 style={{ fontSize: "var(--t-lg)" }}>{draft.id ? "Editar punto" : "Nuevo punto"}</h2>
              <p className="ro-note"><MousePointerClick size={14} aria-hidden="true" /> {draft.at ? "Tocá el mapa para moverlo." : "Tocá el mapa donde está el punto."}</p>
              <label className="field"><span>Nombre</span><input value={draft.name} onChange={(e) => setDraft({ ...draft, name: e.target.value })} maxLength={80} required placeholder="Ej.: Depósito Norte" /></label>
              <div className="two">
                <label className="field"><span>Tipo</span>
                  <select value={draft.type} onChange={(e) => setDraft({ ...draft, type: e.target.value })}>
                    {CP_TYPES.map(([k, l]) => <option key={k} value={k}>{l}</option>)}
                  </select>
                </label>
                <label className="field"><span>Radio (m)</span>
                  <input type="number" inputMode="numeric" min={10} max={5000} step={1} value={draft.radius} onChange={(e) => setDraft({ ...draft, radius: e.target.value })} aria-invalid={!radiusOk} required />
                </label>
              </div>
              {!radiusOk && <p className="field-err">El radio va de 10 a 5000 metros, en números enteros.</p>}
              {draft.at && <p className="hint num">{draft.at[1].toFixed(6)}, {draft.at[0].toFixed(6)}</p>}
              <div className="actions">
                <button className="btn primary" disabled={busy || !draft.name.trim() || !draft.at || !radiusOk}>{busy ? "Guardando…" : draft.id ? "Guardar cambios" : "Crear punto"}</button>
                <button type="button" className="btn ghost" onClick={() => { setDraft(null); setErr(null); }}>Cancelar</button>
                <span className="sp" />
                {draft.id && <button type="button" className="icon-btn" onClick={del} aria-label="Borrar punto" title="Borrar punto"><Trash2 size={16} /></button>}
              </div>
            </form>
          ) : !fc ? <div className="row-skel" /> : !points.length ? (
            <Empty icon={MapPin} title="Sin puntos de control">{edit ? "Creá uno con “Nuevo punto” y marcalo en el mapa." : "Un administrador puede crearlos."}</Empty>
          ) : (
            <ul className="mw-list">
              {points.map((p) => (
                <li key={p.id}>
                  <button className={"mw-row" + (sel === p.id ? " on" : "")} onClick={() => open(p)}>
                    <b>{p.name}</b>
                    <span className="num muted small">{p.radius_m} m</span>
                    <small>{TYPE_LABEL[p.type ?? ""] ?? p.type ?? "Sin tipo"}</small>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      </aside>
      <div className={"mw-map" + (draft ? " drawing" : "")}>
        <div ref={el} className="map" role="region" aria-label="Mapa de puntos de control" />
      </div>
    </div>
  );
}
