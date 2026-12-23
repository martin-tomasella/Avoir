// report-run — genera los reportes programados que vencieron y los envía (AV-07).
// Lo llama pg_cron cada 15 min. CSV (abre directo en Excel) en el bucket privado "reports" + link firmado por 7 días.
// Email por Resend si existe RESEND_API_KEY (remitente REPORTS_FROM); sin clave queda "generated" con el link en la web.
// WhatsApp: pendiente de la central de avisos (NC-01).
// Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY, RESEND_API_KEY (opcional), REPORTS_FROM (opcional).
import { createClient } from "jsr:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
const RESEND = Deno.env.get("RESEND_API_KEY");
const FROM = Deno.env.get("REPORTS_FROM") ?? "Avoir <reportes@avoir.app>";
const KIND: Record<string, string> = { visits: "Visitas", tasks: "Tareas", alarms: "Alarmas", forms: "Formularios", patrols: "Rondas", workday: "Jornadas" };
type Due = { id: string; company_id: string; company: string; name: string; kind: string; recipients: string[]; period_from: string; period_to: string };

function csv(rows: Record<string, unknown>[]) {
  if (!rows.length) return "Sin datos en el período\r\n";
  const cols = Object.keys(rows[0]);
  const cell = (v: unknown) => { const s = v == null ? "" : String(v); return /[";\r\n]/.test(s) ? `"${s.replaceAll('"', '""')}"` : s; };
  // Separador ";" y BOM: Excel en español lo abre en columnas y con tildes.
  return "\uFEFF" + [cols.join(";"), ...rows.map((r) => cols.map((c) => cell(r[c])).join(";"))].join("\r\n") + "\r\n";
}
const fmt = (s: string) => new Date(s).toLocaleString("es-AR", { timeZone: "America/Argentina/Buenos_Aires", dateStyle: "short", timeStyle: "short" });

async function run(d: Due) {
  const { data: run } = await db.from("report_run").insert({ company_id: d.company_id, schedule_id: d.id, kind: d.kind,
    period_from: d.period_from, period_to: d.period_to }).select("id").single();
  await db.from("report_schedule").update({ last_run_at: new Date().toISOString() }).eq("id", d.id);
  try {
    const { data: rows, error } = await db.rpc("report_rows", { p_company: d.company_id, p_kind: d.kind, p_from: d.period_from, p_to: d.period_to });
    if (error) throw error;
    const path = `${d.company_id}/${d.period_to.slice(0, 10)}-${d.kind}-${run!.id}.csv`;
    const up = await db.storage.from("reports").upload(path, new Blob([csv(rows)], { type: "text/csv;charset=utf-8" }));
    if (up.error) throw up.error;
    const { data: link } = await db.storage.from("reports").createSignedUrl(path, 7 * 86400);
    let status = "generated", err: string | null = null;
    if (RESEND) {
      const r = await fetch("https://api.resend.com/emails", {
        method: "POST", headers: { Authorization: `Bearer ${RESEND}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from: FROM, to: d.recipients,
          subject: `${d.name} · ${KIND[d.kind]} · ${fmt(d.period_from)} a ${fmt(d.period_to)}`,
          html: `<p>${d.company}: reporte de <b>${KIND[d.kind]}</b> del ${fmt(d.period_from)} al ${fmt(d.period_to)} (${rows.length} filas).</p>
                 <p><a href="${link?.signedUrl}">Descargar CSV</a> (el link vence en 7 días).</p>` }),
      });
      if (r.ok) status = "sent"; else err = `email: ${r.status} ${(await r.text()).slice(0, 200)}`;
    } else err = "Sin proveedor de email configurado (RESEND_API_KEY): descargar desde la web";
    await db.from("report_run").update({ status: RESEND && err ? "error" : status, rows: rows.length, file_path: path, error: err }).eq("id", run!.id);
    return status;
  } catch (e) {
    await db.from("report_run").update({ status: "error", error: String((e as Error).message ?? e).slice(0, 500) }).eq("id", run!.id);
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
