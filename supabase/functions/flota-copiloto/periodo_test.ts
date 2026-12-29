import { periodo } from "./periodo.ts";
const ahora = Date.parse("2026-12-29T02:30:00Z"); // lunes 28/12 23:30 en Argentina
const f = (q: string, d = 7) => periodo(q, d, ahora).slice(0, 2).map((x) => (x as Date).toISOString().slice(0, 16)).join(" ");
Deno.test("períodos en hora argentina", () => {
  const casos: [string, string][] = [
    [f("¿Qué quedó sin cerrar ayer?"), "2026-12-27T03:00 2026-12-28T03:00"],
    [f("km de anteayer"), "2026-12-26T03:00 2026-12-27T03:00"],
    [f("¿Quién hizo más km esta semana?"), "2026-12-28T03:00 2026-12-29T02:30"],
    [f("la semana pasada"), "2026-12-21T03:00 2026-12-28T03:00"],
    [f("este mes"), "2026-12-01T03:00 2026-12-29T02:30"],
    [f("alarmas abiertas"), "2026-12-22T03:00 2026-12-29T02:30"],
    [f("alarmas", 1), "2026-12-28T03:00 2026-12-29T02:30"],
  ];
  for (const [a, b] of casos) if (a !== b) throw new Error(`${a} ≠ ${b}`);
});
