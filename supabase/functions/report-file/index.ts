// report-file — link corto y con vencimiento para bajar un reporte enviado (AV-07): /report-file?id=<uuid>&f=pdf|xlsx
// Sin sesión (verify_jwt=false): quien recibe el reporte puede no tener usuario. El id es aleatorio y vale 7 días.
// Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY.
import { createClient } from "jsr:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

Deno.serve(async (req) => {
  const q = new URL(req.url).searchParams, id = q.get("id") ?? "", f = q.get("f") ?? "pdf";
  const no = () => new Response("Este link no existe o ya venció. Pedí el reporte de nuevo.", { status: 404, headers: { "Content-Type": "text/plain; charset=utf-8" } });
  if (!/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(id) || !["pdf", "xlsx"].includes(f)) return no();
  const { data: path } = await db.rpc("report_file", { p_run: id, p_format: f });
  if (!path) return no();
  const { data } = await db.storage.from("reports").createSignedUrl(path as string, 300, { download: true });
  return data ? new Response(null, { status: 302, headers: { Location: data.signedUrl, "Cache-Control": "no-store" } }) : no();
});
