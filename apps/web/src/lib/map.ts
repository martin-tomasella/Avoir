import { useEffect, useRef, useState } from "react";
import maplibregl, { type GeoJSONSource, type LayerSpecification, type StyleSpecification } from "maplibre-gl";
import { MAP_STYLE, supabase } from "./supabase";
import { useTheme } from "./theme";

export type Theme = "dark" | "light";

/**
 * Base: teselas estándar de OpenStreetMap. Modo oscuro: las mismas teselas invertidas y
 * desaturadas por el propio renderer (no un filtro CSS, que también invertiría los
 * recorridos y marcadores dibujados encima). VITE_MAP_STYLE, si está, se usa tal cual.
 * ponytail: tile.openstreetmap.org es para uso moderado (política de uso de OSM);
 * con muchos operadores conectados, pasar a un proveedor de teselas o servidor propio.
 */
function osm(theme: Theme): StyleSpecification {
  const dark = theme === "dark";
  return {
    version: 8,
    sources: {
      osm: {
        type: "raster", tileSize: 256, maxzoom: 19, tiles: ["https://tile.openstreetmap.org/{z}/{x}/{y}.png"],
        attribution: '© <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">OpenStreetMap</a>',
      },
    },
    layers: [
      { id: "bg", type: "background", paint: { "background-color": dark ? "#141316" : "#f2efe9" } },
      {
        id: "osm", type: "raster", source: "osm",
        paint: dark ? { "raster-brightness-min": 0.92, "raster-brightness-max": 0.06, "raster-hue-rotate": 180, "raster-saturation": -1, "raster-contrast": 0.05 } : {},
      },
    ],
  };
}

const styleFor = (theme: Theme): string | StyleSpecification => MAP_STYLE || osm(theme);

export function createMap(container: HTMLElement, theme: Theme): maplibregl.Map {
  const map = new maplibregl.Map({
    container,
    center: [-58.43, -34.61],
    zoom: 11,
    attributionControl: { compact: true },
  });
  map.on("style.load", () => ready.add(map));
  setMapTheme(map, theme);
  map.addControl(new maplibregl.NavigationControl({ showCompass: false }), "bottom-right");
  return map;
}

// Estilo cargado (capas propias ya se pueden agregar). No usar map.isStyleLoaded(): con teselas
// raster queda en false mientras bajan las teselas y lo dibujado en ese lapso se perdía.
const ready = new WeakSet<maplibregl.Map>();
export const styleReady = (map: maplibregl.Map) => ready.has(map);

export function setMapTheme(map: maplibregl.Map, theme: Theme) {
  ready.delete(map);
  map.setStyle(styleFor(theme));
}

export function fitTo(map: maplibregl.Map, pts: { lat: number; lon: number }[], maxZoom = 15) {
  if (!pts.length) return;
  const b = new maplibregl.LngLatBounds();
  for (const p of pts) b.extend([p.lon, p.lat]);
  map.fitBounds(b, { padding: 64, maxZoom, duration: 600 });
}

/** Mapa para pantallas de edición: `styled` cambia tras cada carga de estilo (tema) para redibujar capas. */
export function useMapView() {
  const theme = useTheme();
  const el = useRef<HTMLDivElement>(null);
  const [map, setMap] = useState<maplibregl.Map | null>(null);
  const [styled, setStyled] = useState(0);
  useEffect(() => {
    const m = createMap(el.current!, theme);
    m.on("style.load", () => setStyled((n) => n + 1));
    setMap(m);
    return () => { m.remove(); setMap(null); };
  }, []);
  useEffect(() => { if (map) setMapTheme(map, theme); }, [theme]);
  return { el, map, styled };
}

export type FC = GeoJSON.FeatureCollection;
const EMPTY: FC = { type: "FeatureCollection", features: [] };

export async function fetchGeo(fn: "geozones_geojson" | "control_points_geojson" | "ble_tags_geojson"): Promise<FC> {
  const { data, error } = await supabase.rpc(fn as "geozones_geojson");
  if (error) throw error;
  return (data as unknown as FC) ?? EMPTY;
}

export const cssVar = (n: string) => getComputedStyle(document.documentElement).getPropertyValue(n).trim() || "#e86bd8";

/** Crea o actualiza una fuente GeoJSON con sus capas (se vuelve a llamar tras cada cambio de estilo). */
export function setGeo(map: maplibregl.Map, id: string, data: FC, layers: LayerSpecification[], before?: string) {
  const src = map.getSource(id) as GeoJSONSource | undefined;
  if (src) { src.setData(data); return; }
  map.addSource(id, { type: "geojson", data });
  for (const l of layers) map.addLayer(l, before && map.getLayer(before) ? before : undefined);
}

export function zoneLayers(src: string): LayerSpecification[] {
  const c = cssVar("--accent");
  return [
    { id: `${src}-fill`, type: "fill", source: src, paint: { "fill-color": c, "fill-opacity": 0.1 } },
    { id: `${src}-line`, type: "line", source: src, paint: { "line-color": c, "line-width": 1.5, "line-opacity": 0.75 } },
  ];
}

/** Geozonas activas como capa semitransparente de solo lectura (mapa en vivo y recorridos). */
export function showZones(map: maplibregl.Map, before?: string) {
  let fc: FC | null = null;
  const draw = () => {
    if (!fc || !styleReady(map)) return;
    setGeo(map, "zones", { ...fc, features: fc.features.filter((f) => f.properties?.active) }, zoneLayers("zones"), before);
  };
  map.on("style.load", draw);
  // Sin la RPC (0010 sin aplicar) o sin permisos el mapa sigue funcionando, solo sin zonas.
  fetchGeo("geozones_geojson").then((f) => { fc = f; draw(); }, () => {});
}

/** AV-05 — Herramientas con beacon: punto donde se vio por última vez. `focus` centra y abre una. */
export function showTags(map: maplibregl.Map, focus: string | null) {
  let fc: FC | null = null;
  const draw = () => {
    if (!fc || !styleReady(map)) return;
    const c = cssVar("--accent");
    setGeo(map, "tags", fc, [{ id: "tags", type: "circle", source: "tags",
      paint: { "circle-radius": 6, "circle-color": c, "circle-stroke-width": 2, "circle-stroke-color": "#fff" } }]);
  };
  const open = (f: GeoJSON.Feature) => {
    const p = f.properties as { name: string; last_seen_at: string; seen_by: string | null };
    new maplibregl.Popup({ offset: 10 }).setLngLat((f.geometry as GeoJSON.Point).coordinates as [number, number])
      .setText(`${p.name} · visto ${new Date(p.last_seen_at).toLocaleString("es-AR", { dateStyle: "short", timeStyle: "short" })}${p.seen_by ? ` por ${p.seen_by}` : ""}`)
      .addTo(map);
  };
  map.on("style.load", draw);
  map.on("click", "tags", (e) => { if (e.features?.[0]) open(e.features[0]); });
  map.on("mouseenter", "tags", () => { map.getCanvas().style.cursor = "pointer"; });
  map.on("mouseleave", "tags", () => { map.getCanvas().style.cursor = ""; });
  fetchGeo("ble_tags_geojson").then((f) => {
    fc = f; draw();
    const t = f.features.find((x) => x.properties?.id === focus);
    if (t) { map.jumpTo({ center: (t.geometry as GeoJSON.Point).coordinates as [number, number], zoom: 16 }); open(t); }
  }, () => {});
}
