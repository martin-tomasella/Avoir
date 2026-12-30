// report-run — genera los reportes programados que vencieron, en PDF y XLSX, y los manda por la central de avisos (AV-07).
// Lo llaman pg_cron cada 15 min y "Enviar ahora". Archivos en el bucket privado "reports"; el link corto lo resuelve report-file.
// Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY.
import { createClient } from "jsr:@supabase/supabase-js@2";
import { pdf, prepare, type Rows, xlsx } from "./files.ts";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const KIND: Record<string, string> = { visits: "Visitas", tasks: "Tareas", alarms: "Alarmas", forms: "Formularios", patrols: "Rondas", workday: "Jornadas", km: "Kilómetros" };
type Due = { id: string; company_id: string; company: string; name: string; kind: string; manual: boolean; assets: string[] | null; filter: string | null; period_from: string; period_to: string };
const fmt = (s: string) => new Date(s).toLocaleString("es-AR", { timeZone: "America/Argentina/Buenos_Aires", dateStyle: "short", timeStyle: "short", hourCycle: "h23" });

async function run(d: Due) {
  // Se marca antes de generar: si algo falla no se repite cada 15 minutos.
  await db.from("report_schedule").update(d.manual ? { run_requested_at: null } : { last_run_at: new Date().toISOString() }).eq("id", d.id);
  const ins = await db.from("report_run").insert({ company_id: d.company_id, schedule_id: d.id, kind: d.kind, period_from: d.period_from, period_to: d.period_to }).select("id").single();
  if (ins.error) return "error";
  const id = ins.data.id as string;
  try {
    const { data, error } = d.kind === "km"
      ? await db.rpc("report_km", { p_company: d.company_id, p_from: d.period_from, p_to: d.period_to, p_assets: d.assets })
      : await db.rpc("report_rows", { p_company: d.company_id, p_kind: d.kind, p_from: d.period_from, p_to: d.period_to, p_assets: d.assets });
    if (error) throw error;
    const rows = prepare(d.kind, data as Rows), base = `${d.company_id}/${d.period_to.slice(0, 10)}-${d.kind}-${id}`;
    const files: [string, Uint8Array, string][] = [
      ["pdf", pdf(rows, `${d.name} · ${KIND[d.kind]}`, `${d.company}${d.filter ? ` · ${d.filter}` : ""} · del ${fmt(d.period_from)} al ${fmt(d.period_to)} · ${rows.length} filas`), "application/pdf"],
      ["xlsx", xlsx(rows, KIND[d.kind]), "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"]];
    for (const [ext, body, type] of files) {
      const up = await db.storage.from("reports").upload(`${base}.${ext}`, body, { contentType: type });
      if (up.error) throw up.error;
    }
    await db.from("report_run").update({ status: "generated", rows: rows.length, file_pdf: `${base}.pdf`, file_xlsx: `${base}.xlsx` }).eq("id", id);
    const sent = await db.rpc("report_deliver", { p_run: id });
    if (sent.error) throw sent.error;
    return "sent";
  } catch (e) {
    await db.from("report_run").update({ status: "error", error: String((e as Error).message ?? e).slice(0, 500) }).eq("id", id);
    return "error";
  }
}

Deno.serve(async () => {
  const { data, error } = await db.rpc("report_due");
  if (error) return Response.json({ error: error.message }, { status: 500 });
  const res = [];
  for (const d of data as Due[]) res.push(await run(d));
  return Response.json({ processed: res.length, results: res });
});
