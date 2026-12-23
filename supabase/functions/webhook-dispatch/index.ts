// webhook-dispatch — envía las entregas de webhook vencidas, firmadas con HMAC-SHA256 (NC-02 / AV-08).
// Lo llama pg_cron cada minuto. Invocarlo de más no hace daño: solo procesa lo vencido.
// Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY.
import { createClient } from "jsr:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
type Due = { id: number; event: string; payload: unknown; attempt: number; url: string; secret: string };

async function sign(secret: string, body: string) {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const s = await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(body));
  return [...new Uint8Array(s)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function send(d: Due) {
  const body = JSON.stringify(d.payload);
  try {
    const r = await fetch(d.url, {
      method: "POST",
      headers: { "Content-Type": "application/json", "User-Agent": "Avoir-Webhooks/1", "X-Event": d.event,
        "X-Delivery": String(d.id), "X-Signature": `sha256=${await sign(d.secret, body)}` },
      body, signal: AbortSignal.timeout(10_000), redirect: "manual",
    });
    await db.rpc("webhook_mark", { p_id: d.id, p_ok: r.ok, p_code: r.status, p_body: (await r.text()).slice(0, 500) });
    return r.ok;
  } catch (e) {
    await db.rpc("webhook_mark", { p_id: d.id, p_ok: false, p_code: null, p_body: String(e).slice(0, 500) });
    return false;
  }
}

Deno.serve(async () => {
  const { data, error } = await db.rpc("webhook_take_due", { p_limit: 50 });
  if (error) return new Response(JSON.stringify({ error: error.message }), { status: 500 });
  const due = data as Due[];
  const res = await Promise.all(due.map(send));
  return Response.json({ sent: res.filter(Boolean).length, failed: res.filter((x) => !x).length });
});
