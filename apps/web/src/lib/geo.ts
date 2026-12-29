// Geometría pura (sin red ni mapa): WKT para insertar en geography y lectura de puntos.
export type LonLat = [number, number];
const r7 = (n: number) => +n.toFixed(7);

/** EWKT de polígono para geography: cierra el anillo si hace falta. */
export function polygonWkt(pts: LonLat[]): string {
  if (pts.length < 3) throw new Error("Un polígono necesita al menos 3 puntos");
  const ring = [...pts];
  const [f, l] = [ring[0], ring[ring.length - 1]];
  if (f[0] !== l[0] || f[1] !== l[1]) ring.push(f);
  return `SRID=4326;POLYGON((${ring.map(([x, y]) => `${r7(x)} ${r7(y)}`).join(", ")}))`;
}

export const pointWkt = ([lon, lat]: LonLat) => `SRID=4326;POINT(${r7(lon)} ${r7(lat)})`;

/** Círculo aproximado (anillo cerrado) de `m` metros alrededor de un punto, para dibujar radios. */
export function circleRing([lon, lat]: LonLat, m: number, steps = 48): LonLat[] {
  const dLat = m / 111_320;
  const dLon = m / (111_320 * Math.cos((lat * Math.PI) / 180));
  const ring: LonLat[] = [];
  for (let i = 0; i <= steps; i++) {
    const a = (i / steps) * 2 * Math.PI;
    ring.push([lon + dLon * Math.cos(a), lat + dLat * Math.sin(a)]);
  }
  return ring;
}

/** Punto de una columna geography tal como llega de PostgREST (EWKB hex) o como GeoJSON. */
export function parsePoint(g: unknown): { lat: number; lon: number } | null {
  if (g && typeof g === "object") {
    const c = (g as { type?: string; coordinates?: number[] }).coordinates;
    return (g as { type?: string }).type === "Point" && c?.length === 2 ? { lon: c[0], lat: c[1] } : null;
  }
  if (typeof g !== "string" || !/^[0-9a-f]+$/i.test(g) || g.length < 42) return null;
  const b = new Uint8Array(g.match(/../g)!.map((h) => parseInt(h, 16)));
  const v = new DataView(b.buffer);
  const le = b[0] === 1;
  const type = v.getUint32(1, le);
  if ((type & 0xff) !== 1) return null;
  const o = 5 + (type & 0x20000000 ? 4 : 0);
  if (b.length < o + 16) return null;
  return { lon: v.getFloat64(o, le), lat: v.getFloat64(o + 8, le) };
}

/**
 * ¿El polígono (anillo abierto) se cruza a sí mismo? Un "moño" es inválido para PostGIS y
 * haría fallar st_covers en el trigger de posiciones, así que no se deja guardar.
 */
export function selfIntersects(pts: LonLat[]): boolean {
  const n = pts.length;
  const cross = (o: LonLat, a: LonLat, b: LonLat) => (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0]);
  const hit = (p1: LonLat, p2: LonLat, q1: LonLat, q2: LonLat) =>
    cross(p1, p2, q1) * cross(p1, p2, q2) < 0 && cross(q1, q2, p1) * cross(q1, q2, p2) < 0;
  for (let i = 0; i < n; i++)
    for (let j = i + 2; j < n; j++) {
      if (i === 0 && j === n - 1) continue; // lados vecinos por el cierre
      if (hit(pts[i], pts[(i + 1) % n], pts[j], pts[(j + 1) % n])) return true;
    }
  return false;
}

export const osmUrl = (p: { lat: number; lon: number }) => `https://www.openstreetmap.org/?mlat=${p.lat}&mlon=${p.lon}#map=17/${p.lat}/${p.lon}`;
