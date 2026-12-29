import { schedule, solve, type Stop } from "./solver.ts";
const eq = (a: unknown, b: unknown) => { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${JSON.stringify(a)} ≠ ${JSON.stringify(b)}`); };
const line = (xs: number[]) => xs.map((a) => xs.map((b) => Math.abs(a - b) * 60)); // puntos sobre una ruta, 1 min por unidad

Deno.test("ordena por cercanía desde donde está el técnico", () => {
  const t = line([0, 30, 10, 20]);
  eq(solve([1, 2, 3].map((node) => ({ node, service: 600 })), [{ start: 0, ready: 0 }], t), [[1, 2, 0]]);
});
Deno.test("la ventana horaria manda sobre la cercanía", () => {
  const t = line([0, 30, 10, 20]); // la más lejana tiene que ser antes del minuto 40
  const stops: Stop[] = [{ node: 1, service: 600, to: 40 * 60 }, { node: 2, service: 600 }, { node: 3, service: 600 }];
  const [r] = solve(stops, [{ start: 0, ready: 0 }], t);
  eq(schedule(r, { start: 0, ready: 0 }, stops, t).visits.every((v) => v.late === 0), true);
});
Deno.test("si llega antes de la ventana espera, y avisa el atraso", () => {
  const t = line([0, 10]);
  eq(schedule([0], { start: 0, ready: 0 }, [{ node: 1, service: 0, from: 3600 }], t).visits[0].eta, 3600);
  eq(schedule([0], { start: 0, ready: 0 }, [{ node: 1, service: 0, to: 300 }], t).visits[0].late, 300);
});
Deno.test("reparte entre dos técnicos por zona y sin dejar a nadie sin trabajo", () => {
  const t = line([0, 100, 5, 6, 7, 95, 96, 97]);
  const r = solve([2, 3, 4, 5, 6, 7].map((node) => ({ node, service: 1200 })), [{ start: 0, ready: 0 }, { start: 1, ready: 0 }], t);
  eq(r.map((x) => [...x].sort()), [[0, 1, 2], [3, 4, 5]]);
});
Deno.test("25 paradas: rápido y no peor que el orden de carga ni que ir siempre al más cercano", () => {
  let s = 7; const rnd = () => (s = (s * 16807) % 2147483647) / 2147483647;
  const p = Array.from({ length: 26 }, () => [rnd() * 60, rnd() * 60]);
  const t = p.map((a) => p.map((b) => Math.hypot(a[0] - b[0], a[1] - b[1]) * 60));
  const stops = p.slice(1).map((_, i) => ({ node: i + 1, service: 900 })), tech = { start: 0, ready: 0 };
  const t0 = performance.now(), [r] = solve(stops, [tech], t), ms = performance.now() - t0;
  const near: number[] = []; let at = 0;
  while (near.length < 25) { const n = stops.map((_, i) => i).filter((i) => !near.includes(i)).sort((a, b) => t[at][a + 1] - t[at][b + 1])[0]; near.push(n); at = n + 1; }
  const c = (x: number[]) => schedule(x, tech, stops, t).cost;
  eq([...r].sort((a, b) => a - b), stops.map((_, i) => i));
  if (c(r) > c(near)) throw new Error(`peor que el vecino más cercano: ${c(r)} > ${c(near)}`);
  if (ms > 1000) throw new Error(`lento: ${ms} ms`);
  console.log(`25 paradas en ${ms.toFixed(0)} ms; ${(100 * (1 - c(r) / c(near))).toFixed(0)} % mejor que ir al más cercano`);
});
