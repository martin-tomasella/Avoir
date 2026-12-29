// Orden de paradas para uno o varios técnicos (NC-04 / AV-02). Sin dependencias: recibe la matriz de tiempos de OSRM.
// ponytail: inserción más barata + mejora local (mover e invertir); no garantiza el óptimo, pero con 25 paradas queda
// a pocos puntos y tarda milisegundos. Pasar a VROOM/OR-Tools si aparecen cientos de paradas o capacidad de carga.

/** Tiempos en segundos desde el inicio del día de trabajo. `node` = índice en la matriz. */
export type Stop = { node: number; service: number; from?: number; to?: number };
export type Tech = { start?: number; ready: number }; // start = nodo de partida; sin él, arranca en la primera parada
export type Timed = { stop: number; eta: number; late: number };

const LATE = 5; // cada segundo de atraso pesa como 5 de viaje

export function schedule(route: number[], tech: Tech, stops: Stop[], time: number[][]): { visits: Timed[]; end: number; cost: number } {
  let t = tech.ready, prev = tech.start, travel = 0, late = 0;
  const visits = route.map((i) => {
    const s = stops[i], leg = prev == null ? 0 : time[prev][s.node];
    travel += leg;
    const eta = Math.max(t + leg, s.from ?? -Infinity); // si llega antes de la ventana, espera
    const l = Math.max(0, eta - (s.to ?? Infinity));
    late += l;
    t = eta + s.service;
    prev = s.node;
    return { stop: i, eta, late: l };
  });
  return { visits, end: t, cost: travel + LATE * late + 0.1 * (t - tech.ready) };
}

export function solve(stops: Stop[], techs: Tech[], time: number[][]): number[][] {
  const routes: number[][] = techs.map(() => []);
  const one = (k: number, r: number[]) => schedule(r, techs[k], stops, time);
  // Total + la jornada más larga: junta por cercanía sin cargar todo en una persona.
  const total = (rs: number[][]) => {
    let c = 0, max = 0;
    rs.forEach((r, k) => { const s = one(k, r); c += s.cost; max = Math.max(max, r.length ? s.end - techs[k].ready : 0); });
    return c + (techs.length > 1 ? 0.5 * max : 0);
  };
  const put = (rs: number[][], k: number, at: number, i: number) => rs.map((r, j) => j === k ? [...r.slice(0, at), i, ...r.slice(at)] : r);

  let best = routes;
  // Primero las que tienen ventana más ajustada.
  const pending = stops.map((_, i) => i).sort((a, b) => (stops[a].to ?? Infinity) - (stops[b].to ?? Infinity) || a - b);
  for (const i of pending) {
    let c = Infinity, next = best;
    for (let k = 0; k < techs.length; k++) for (let at = 0; at <= best[k].length; at++) {
      const cand = put(best, k, at, i), x = total(cand);
      if (x < c) { c = x; next = cand; }
    }
    best = next;
  }
  let cost = total(best);
  for (let improved = true; improved;) {
    improved = false;
    const tryIt = (cand: number[][]) => { const x = total(cand); if (x < cost - 1e-6) { best = cand; cost = x; improved = true; return true; } return false; };
    move: for (let i = 0; i < stops.length; i++) {
      const without = best.map((r) => r.filter((x) => x !== i));
      for (let k = 0; k < techs.length; k++) for (let at = 0; at <= without[k].length; at++) if (tryIt(put(without, k, at, i))) continue move;
    }
    for (let k = 0; k < techs.length; k++) for (let a = 0; a < best[k].length - 1; a++) for (let b = a + 1; b < best[k].length; b++) {
      const r = best[k];
      tryIt(best.map((x, j) => j === k ? [...r.slice(0, a), ...r.slice(a, b + 1).reverse(), ...r.slice(b + 1)] : x));
    }
  }
  return best;
}
