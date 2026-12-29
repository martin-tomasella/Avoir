// Helpers puros de telemetría (sin React ni Supabase): estado por tiempo, distancias y calidad de recorridos.

export type Freshness = "online" | "recent" | "offline";
export const ONLINE_MS = 2 * 60_000;
export const RECENT_MS = 30 * 60_000;

/** En línea < 2 min, reciente < 30 min, si no (o sin dato) sin reporte. */
export function freshness(ts: string | null | undefined, now = Date.now()): Freshness {
  if (!ts) return "offline";
  const age = now - new Date(ts).getTime();
  if (age < ONLINE_MS) return "online";
  if (age < RECENT_MS) return "recent";
  return "offline";
}

/** El más nuevo de varios timestamps ISO (ignora nulos). */
export function latest(...ts: (string | null | undefined)[]): string | null {
  let best: string | null = null;
  for (const t of ts) if (t && (!best || new Date(t) > new Date(best))) best = t;
  return best;
}

type LatLon = { lat: number; lon: number };

export function haversineKm(a: LatLon, b: LatLon): number {
  const R = 6371.0088;
  const rad = Math.PI / 180;
  const dLat = (b.lat - a.lat) * rad;
  const dLon = (b.lon - a.lon) * rad;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(a.lat * rad) * Math.cos(b.lat * rad) * Math.sin(dLon / 2) ** 2;
  return 2 * R * Math.asin(Math.min(1, Math.sqrt(h)));
}

export type TrackPoint = { ts: string; lat: number; lon: number; speed: number | null };
export type Gap = { from: string; to: string; seconds: number; lat: number; lon: number; index: number };
export type TrackSummary = {
  count: number;
  meanIntervalS: number | null;
  medianIntervalS: number | null;
  gaps: Gap[];
  distanceKm: number;
  durationS: number;
  maxSpeed: number | null;
  avgSpeed: number | null;
};

/** Resumen de calidad de un recorrido ordenado por ts. `gapS`: umbral de hueco (5 min). */
export function summarizeTrack(pts: TrackPoint[], gapS = 300): TrackSummary {
  const intervals: number[] = [];
  const gaps: Gap[] = [];
  let distanceKm = 0;
  for (let i = 1; i < pts.length; i++) {
    const s = (new Date(pts[i].ts).getTime() - new Date(pts[i - 1].ts).getTime()) / 1000;
    intervals.push(s);
    distanceKm += haversineKm(pts[i - 1], pts[i]);
    if (s > gapS) gaps.push({ from: pts[i - 1].ts, to: pts[i].ts, seconds: s, lat: pts[i - 1].lat, lon: pts[i - 1].lon, index: i - 1 });
  }
  const sorted = [...intervals].sort((a, b) => a - b);
  const mid = sorted.length >> 1;
  const speeds = pts.map((p) => p.speed).filter((v): v is number => v != null);
  return {
    count: pts.length,
    meanIntervalS: intervals.length ? intervals.reduce((a, b) => a + b, 0) / intervals.length : null,
    medianIntervalS: sorted.length ? (sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2) : null,
    gaps,
    distanceKm,
    durationS: pts.length > 1 ? (new Date(pts[pts.length - 1].ts).getTime() - new Date(pts[0].ts).getTime()) / 1000 : 0,
    maxSpeed: speeds.length ? Math.max(...speeds) : null,
    avgSpeed: speeds.length ? speeds.reduce((a, b) => a + b, 0) / speeds.length : null,
  };
}

/** Agrupa filas por hora local del día: [{batches, pos}] × 24. */
export function hourly(rows: { at: string; pos: number }[]): { batches: number; pos: number }[] {
  const out = Array.from({ length: 24 }, () => ({ batches: 0, pos: 0 }));
  for (const r of rows) {
    const h = new Date(r.at).getHours();
    out[h].batches++;
    out[h].pos += r.pos;
  }
  return out;
}

export function ago(ts: string | null | undefined, now = Date.now()): string {
  if (!ts) return "nunca";
  const s = Math.max(0, Math.round((now - new Date(ts).getTime()) / 1000));
  if (s < 60) return `hace ${s} s`;
  const m = Math.floor(s / 60);
  if (m < 60) return `hace ${m} min`;
  const h = Math.floor(m / 60);
  if (h < 24) return `hace ${h} h ${m % 60} min`;
  return `hace ${Math.floor(h / 24)} d`;
}

export function fmtDuration(s: number | null): string {
  if (s == null) return "—";
  if (s < 60) return `${Math.round(s)} s`;
  const m = Math.floor(s / 60);
  if (m < 60) return `${m} min ${String(Math.round(s % 60)).padStart(2, "0")} s`;
  return `${Math.floor(m / 60)} h ${String(m % 60).padStart(2, "0")} min`;
}

/** Identificador enmascarado: primeros/últimos 4. */
export function maskId(id: string): string {
  return id.length <= 8 ? id : `${id.slice(0, 4)}…${id.slice(-4)}`;
}

export function toCsv(pts: TrackPoint[]): string {
  return ["ts,lat,lon,speed_kmh", ...pts.map((p) => `${p.ts},${p.lat},${p.lon},${p.speed ?? ""}`)].join("\n");
}
