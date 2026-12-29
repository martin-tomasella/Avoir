const DIA = 864e5, TZ = -3 * 36e5; // ponytail: hora argentina fija; usar company.timezone cuando haya empresas de otro huso

/** Período que nombra la pregunta ("ayer", "esta semana"…); si no nombra ninguno, el que eligió la pantalla. */
export function periodo(pregunta: string, dias: number, ahora = Date.now()): [Date, Date, string] {
  const hoy = Math.floor((ahora + TZ) / DIA) * DIA - TZ, fin = new Date(ahora);
  const lunes = hoy - ((new Date(hoy + TZ).getUTCDay() + 6) % 7) * DIA;
  const d = new Date(hoy + TZ), mes = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), 1) - TZ;
  const q = pregunta.toLowerCase();
  if (/\banteayer\b/.test(q)) return [new Date(hoy - 2 * DIA), new Date(hoy - DIA), "anteayer"];
  if (/\bayer\b/.test(q)) return [new Date(hoy - DIA), new Date(hoy), "ayer"];
  if (/\bhoy\b/.test(q)) return [new Date(hoy), fin, "hoy"];
  if (/semana pasada/.test(q)) return [new Date(lunes - 7 * DIA), new Date(lunes), "la semana pasada"];
  if (/esta semana/.test(q)) return [new Date(lunes), fin, "esta semana"];
  if (/este mes/.test(q)) return [new Date(mes), fin, "este mes"];
  return dias === 1 ? [new Date(hoy), fin, "hoy"] : [new Date(hoy - (dias - 1) * DIA), fin, `últimos ${dias} días`];
}
