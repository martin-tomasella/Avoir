import { describe, expect, it } from "vitest";
import { freshness, haversineKm, summarizeTrack, hourly, maskId, latest, type TrackPoint } from "./telemetry";

const NOW = new Date("2026-12-06T12:00:00Z").getTime();
const at = (minAgo: number) => new Date(NOW - minAgo * 60_000).toISOString();

describe("freshness", () => {
  it("clasifica por antigüedad del último reporte", () => {
    expect(freshness(at(1), NOW)).toBe("online");
    expect(freshness(at(2.5), NOW)).toBe("recent");
    expect(freshness(at(29), NOW)).toBe("recent");
    expect(freshness(at(31), NOW)).toBe("offline");
    expect(freshness(null, NOW)).toBe("offline");
  });
  it("latest toma el más nuevo e ignora nulos", () => {
    expect(latest(null, at(10), at(1), undefined)).toBe(at(1));
    expect(latest(null)).toBeNull();
  });
});

describe("haversineKm", () => {
  it("Obelisco → Plaza de Mayo ≈ 1,2 km", () => {
    const d = haversineKm({ lat: -34.6037, lon: -58.3816 }, { lat: -34.6083, lon: -58.3712 });
    expect(d).toBeGreaterThan(1.0);
    expect(d).toBeLessThan(1.2);
  });
  it("1° de latitud ≈ 111,2 km", () => {
    expect(haversineKm({ lat: 0, lon: 0 }, { lat: 1, lon: 0 })).toBeCloseTo(111.2, 0);
  });
});

describe("summarizeTrack", () => {
  const base = new Date("2026-12-06T10:00:00Z").getTime();
  const p = (s: number, lat: number, speed: number | null): TrackPoint =>
    ({ ts: new Date(base + s * 1000).toISOString(), lat, lon: 0, speed });

  it("intervalos, huecos > 5 min, distancia, duración y velocidades", () => {
    const pts = [p(0, 0, 10), p(30, 0.001, 20), p(60, 0.002, null), p(660, 0.003, 30)];
    const s = summarizeTrack(pts);
    expect(s.count).toBe(4);
    expect(s.meanIntervalS).toBe(220);
    expect(s.medianIntervalS).toBe(30);
    expect(s.gaps).toHaveLength(1);
    expect(s.gaps[0]).toMatchObject({ seconds: 600, index: 2 });
    expect(s.durationS).toBe(660);
    expect(s.distanceKm).toBeCloseTo(0.3336, 3);
    expect(s.maxSpeed).toBe(30);
    expect(s.avgSpeed).toBe(20);
  });

  it("vacío y un solo punto no rompen", () => {
    expect(summarizeTrack([])).toMatchObject({ count: 0, meanIntervalS: null, medianIntervalS: null, durationS: 0, maxSpeed: null });
    expect(summarizeTrack([p(0, 0, null)])).toMatchObject({ count: 1, gaps: [], distanceKm: 0, avgSpeed: null });
  });
});

describe("hourly / maskId", () => {
  it("agrupa lotes y posiciones por hora local", () => {
    const d = new Date(2026, 11, 6, 9, 15).toISOString();
    const h = hourly([{ at: d, pos: 5 }, { at: d, pos: 3 }]);
    expect(h[9]).toEqual({ batches: 2, pos: 8 });
    expect(h.reduce((a, b) => a + b.batches, 0)).toBe(2);
  });
  it("enmascara primeros/últimos 4", () => {
    expect(maskId("867530912345678")).toBe("8675…5678");
    expect(maskId("abc")).toBe("abc");
  });
});
