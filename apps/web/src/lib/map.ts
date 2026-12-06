import { useEffect, useRef, useState } from "react";
import maplibregl, { type GeoJSONSource, type LayerSpecification, type StyleSpecification } from "maplibre-gl";
import { MAP_STYLE, supabase } from "./supabase";
import { useTheme } from "./theme";

export type Theme = "dark" | "light";

const OFM = "https://tiles.openfreemap.org/styles/";
const LIGHT = MAP_STYLE || OFM + "liberty";
// Con estilo propio (VITE_MAP_STYLE fuera de OpenFreeMap) se usa tal cual en ambos temas.
const OWN = !!MAP_STYLE && !MAP_STYLE.startsWith(OFM);

/**
 * Modo oscuro: positron de OpenFreeMap recoloreado al cargar (no un filtro CSS, que también
 * invertiría los recorridos y marcadores dibujados encima).
 * ponytail: recoloreo por tipo de capa e id; si OpenFreeMap publica un estilo oscuro estable, usarlo directo.
 */
function darken(_prev: StyleSpecification | undefined, next: StyleSpecification): StyleSpecification {
  for (const l of next.layers) {
    const id = l.id;
    const water = /water|ocean|river|lake/.test(id);
    const p = ((l as { paint?: Record<string, unknown> }).paint ??= {});
    if (l.type === "background") p["background-color"] = "#0c1318";
    else if (l.type === "fill") {
      p["fill-color"] = water ? "#08161f" : /building/.test(id) ? "#18232b" : /park|wood|grass|green/.test(id) ? "#101c18" : "#111a20";
      delete p["fill-pattern"];
    } else if (l.type === "line") {
      p["line-color"] = water ? "#0e2230" : /boundary|admin/.test(id) ? "#3b4b57"
        : /motorway|trunk|primary/.test(id) ? "#33434f" : "#222e37";
    } else if (l.type === "symbol") {
      p["text-color"] = "#8d9ea9";
      p["text-halo-color"] = "#0c1318";
    }
  }
  return next;
}

function styleFor(theme: Theme) {
  if (OWN || theme === "light") return { url: LIGHT, transformStyle: undefined };
  return { url: OFM + "positron", transformStyle: darken };
}

export function createMap(container: HTMLElement, theme: Theme): maplibregl.Map {
  const map = new maplibregl.Map({
    container,
    center: [-58.43, -34.61],
    zoom: 11,
    attributionControl: { compact: true },
  });
  setMapTheme(map, theme);
  map.addControl(new maplibregl.NavigationControl({ showCompass: false }), "bottom-right");
  return map;
}

export function setMapTheme(map: maplibregl.Map, theme: Theme) {
  const s = styleFor(theme);
  map.setStyle(s.url, { transformStyle: s.transformStyle });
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

export async function fetchGeo(fn: "geozones_geojson" | "control_points_geojson"): Promise<FC> {
  const { data, error } = await supabase.rpc(fn);
  if (error) throw error;
  return (data as unknown as FC) ?? EMPTY;
}

export const cssVar = (n: string) => getComputedStyle(document.documentElement).getPropertyValue(n).trim() || "#8293ff";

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
    if (!fc || !map.isStyleLoaded()) return;
    setGeo(map, "zones", { ...fc, features: fc.features.filter((f) => f.properties?.active) }, zoneLayers("zones"), before);
  };
  map.on("style.load", draw);
  // Sin la RPC (0010 sin aplicar) o sin permisos el mapa sigue funcionando, solo sin zonas.
  fetchGeo("geozones_geojson").then((f) => { fc = f; draw(); }, () => {});
}
