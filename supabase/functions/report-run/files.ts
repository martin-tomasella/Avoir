// Arma el PDF y el XLSX de un reporte a partir de filas planas (AV-07).
import * as XLSX from "npm:xlsx@0.18.5"; // solo escritura: las vulnerabilidades conocidas de esta versión son al leer archivos
import { jsPDF } from "npm:jspdf@2.5.2";
import { autoTable } from "npm:jspdf-autotable@5.0.2";

export type Rows = Record<string, string | number | null>[];

// jsonb no conserva el orden de las claves: acá se fija el de cada reporte.
const COLS: Record<string, string[]> = {
  visits: ["Fecha", "Cliente", "Agente", "Estado", "Llegada", "Salida", "Notas"],
  tasks: ["Número", "Título", "Estado", "Prioridad", "Agente", "Creada", "Terminada"],
  alarms: ["Fecha", "Tipo", "Agente", "Detalle", "Estado", "Cerrada", "Repeticiones"],
  forms: ["Fecha", "Formulario", "Agente", "Cliente", "Datos", "Íntegro"],
  patrols: ["Ronda", "Agente", "Inicio", "Fin", "Estado", "Puntos marcados", "Puntos totales"],
  workday: ["Día", "Agente", "Inicio", "Fin", "Horas"],
  km: ["Persona", "Km", "Vel. máx. (km/h)", "Vel. promedio en movimiento", "Posiciones", "Último reporte"],
};
const ES: Record<string, string> = {
  scheduled: "Programada", in_progress: "En curso", done: "Realizada", missed: "No realizada", cancelled: "Cancelada", pending: "Pendiente", assigned: "Asignada",
  active: "Abierta", attention: "Reconocida", closed: "Cerrada", completed: "Completa", incomplete: "Incompleta", low: "Baja", normal: "Normal", high: "Alta", critical: "Crítica",
  panic: "Pánico", silent_panic: "Pánico silencioso", lone_worker_timeout: "Hombre solo sin respuesta", fall_detected: "Posible caída", overspeed: "Exceso de velocidad",
  geozone: "Geozona", patrol_incomplete: "Ronda incompleta", patrol_not_started: "Ronda no iniciada", asset_not_seen: "Activo no visto", asset_out_of_zone: "Activo fuera de zona", shift_not_started: "Jornada no iniciada",
};
/** Columnas en orden y estados, prioridades y tipos en castellano. */
export function prepare(kind: string, rows: Rows): Rows {
  return rows.map((r) => Object.fromEntries(COLS[kind].map((c) =>
    [c, ["Estado", "Prioridad", "Tipo"].includes(c) ? ES[String(r[c])] ?? r[c] ?? null : r[c] ?? null])));
}

export function xlsx(rows: Rows, sheet: string): Uint8Array {
  // Un texto que empieza con = + - @ se escribe como texto, nunca como fórmula (json_to_sheet no interpreta fórmulas).
  const ws = rows.length ? XLSX.utils.json_to_sheet(rows) : XLSX.utils.aoa_to_sheet([["Sin datos en el período"]]);
  if (rows.length) ws["!cols"] = Object.keys(rows[0]).map((k) => ({ wch: Math.min(50, Math.max(k.length, ...rows.slice(0, 200).map((r) => String(r[k] ?? "").length)) + 2) }));
  const wb = XLSX.utils.book_new();
  XLSX.utils.book_append_sheet(wb, ws, sheet.slice(0, 31));
  return new Uint8Array(XLSX.write(wb, { type: "array", bookType: "xlsx" }));
}

export function pdf(rows: Rows, title: string, sub: string): Uint8Array {
  const doc = new jsPDF({ orientation: "landscape", format: "a4" });
  doc.setFontSize(16).text(title, 14, 16);
  doc.setFontSize(10).setTextColor(90).text(sub, 14, 23);
  const cols = rows.length ? Object.keys(rows[0]) : ["Sin datos en el período"];
  autoTable(doc, {
    startY: 28, head: [cols], body: rows.map((r) => cols.map((c) => r[c] == null ? "" : String(r[c]).slice(0, 400))),
    styles: { fontSize: 8, cellPadding: 1.6, overflow: "linebreak" }, headStyles: { fillColor: [58, 75, 208] },
    didDrawPage: () => { doc.setFontSize(8).setTextColor(120).text(`Página ${doc.getNumberOfPages()}`, 283, 203, { align: "right" }); },
  });
  return new Uint8Array(doc.output("arraybuffer"));
}
