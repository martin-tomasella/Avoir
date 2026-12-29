// Jornadas: work_schedule.rules = {mon:[["09:00","18:00"]], tue:..., ...}
export const DAYS = [
  ["mon", "Lunes", "Lun"], ["tue", "Martes", "Mar"], ["wed", "Miércoles", "Mié"], ["thu", "Jueves", "Jue"],
  ["fri", "Viernes", "Vie"], ["sat", "Sábado", "Sáb"], ["sun", "Domingo", "Dom"],
] as const;
export type DayKey = (typeof DAYS)[number][0];
export type Range = [string, string];
export type Rules = Partial<Record<DayKey, Range[]>>;

const HM = /^([01]?\d|2[0-3])[:.]([0-5]\d)$/;
const norm = (t: string) => { const m = HM.exec(t.trim()); return m ? `${m[1].padStart(2, "0")}:${m[2]}` : null; };

/** "09:00–13:00, 14:00-18:00" → rangos ordenados. Vacío = franco. Sin cruces de medianoche ni solapes. */
export function parseRanges(text: string): { ranges: Range[] } | { error: string } {
  const parts = text.split(/[,;]/).map((s) => s.trim()).filter(Boolean);
  const ranges: Range[] = [];
  for (const p of parts) {
    const m = p.split(/\s*(?:–|—|-|\ba\b)\s*/);
    const a = m.length === 2 ? norm(m[0]) : null;
    const b = m.length === 2 ? norm(m[1]) : null;
    if (!a || !b) return { error: `“${p}” no es un rango válido. Usá el formato 09:00–18:00.` };
    if (a >= b) return { error: `En “${p}” la hora de fin tiene que ser posterior a la de inicio.` };
    ranges.push([a, b]);
  }
  ranges.sort((x, y) => x[0].localeCompare(y[0]));
  for (let i = 1; i < ranges.length; i++)
    if (ranges[i][0] < ranges[i - 1][1]) return { error: `Los rangos ${formatRanges([ranges[i - 1]])} y ${formatRanges([ranges[i]])} se superponen.` };
  return { ranges };
}

export const formatRanges = (r: Range[] | undefined) => (r ?? []).map(([a, b]) => `${a}–${b}`).join(", ");

/** Resumen legible: "Lun a Vie 09:00–18:00 · Sáb 09:00–13:00". */
export function summarize(rules: Rules | null | undefined): string {
  const out: string[] = [];
  let i = 0;
  while (i < DAYS.length) {
    const txt = formatRanges(rules?.[DAYS[i][0]]);
    let j = i;
    while (j + 1 < DAYS.length && formatRanges(rules?.[DAYS[j + 1][0]]) === txt) j++;
    if (txt) out.push(`${DAYS[i][2]}${j > i ? (j === i + 1 ? " y " : " a ") + DAYS[j][2] : ""} ${txt}`);
    i = j + 1;
  }
  return out.join(" · ") || "Sin horarios";
}
