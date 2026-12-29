import * as XLSX from "npm:xlsx@0.18.5";
import { pdf, prepare, xlsx } from "./files.ts";
const rows = Array.from({ length: 60 }, (_, i) => ({ Fecha: "28/12/2026 09:0" + (i % 10), Cliente: i ? "Peñaflor Ñandú" : "=1+1", Km: i * 1.5, Notas: null }));
Deno.test("XLSX: conserva filas, tildes y números, y no crea fórmulas", () => {
  const ws = XLSX.read(xlsx(rows, "Visitas")).Sheets["Visitas"];
  const back = XLSX.utils.sheet_to_json<Record<string, unknown>>(ws);
  if (back.length !== 60 || back[1].Cliente !== "Peñaflor Ñandú" || back[2].Km !== 3) throw new Error(JSON.stringify(back.slice(0, 3)));
  if (ws.B2.f || ws.B2.v !== "=1+1") throw new Error("fórmula");
});
Deno.test("PDF: varias páginas, y sin datos también sale", () => {
  const b = pdf(rows, "Visitas · Peñaflor", "del 21/12 al 28/12"), s = new TextDecoder("latin1").decode(b);
  if (!s.startsWith("%PDF") || (s.match(/\/Type \/Page\b/g) ?? []).length < 2) throw new Error("pdf");
  if (!new TextDecoder("latin1").decode(pdf([], "x", "y")).startsWith("%PDF")) throw new Error("vacío");
  if (Deno.args.includes("--guardar")) Deno.writeFileSync("/tmp/shot/r.pdf", b);
});
Deno.test("columnas en orden y en castellano", () => {
  const r = prepare("visits", [{ Notas: null, Fecha: "x", Estado: "done", Agente: "Ana", Salida: null, Cliente: "K", Llegada: null }])[0];
  if (Object.keys(r).join() !== "Fecha,Cliente,Agente,Estado,Llegada,Salida,Notas" || r.Estado !== "Realizada") throw new Error(JSON.stringify(r));
});
