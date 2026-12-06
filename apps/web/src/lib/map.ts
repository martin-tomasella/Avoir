import maplibregl, { type StyleSpecification } from "maplibre-gl";
import { MAP_STYLE } from "./supabase";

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
