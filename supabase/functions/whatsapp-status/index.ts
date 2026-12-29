// whatsapp-status — webhook de Meta con el estado real de cada mensaje (NC-01).
// Un número inexistente se acepta al enviar y recién falla acá: en ese caso el aviso sale por email.
// Se despliega con verify_jwt=false; la autenticidad la da la firma X-Hub-Signature-256.
// Env: WA_VERIFY_TOKEN (el que se escribe en Meta al configurar el webhook), WA_APP_SECRET.
import { createClient } from "jsr:@supabase/supabase-js@2";

const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });

async function firmaValida(body: Uint8Array<ArrayBuffer>, header: string | null) {
  const secret = Deno.env.get("WA_APP_SECRET");
  const hex = header?.match(/^sha256=([0-9a-f]{64})$/)?.[1];
  if (!secret || !hex) return false;
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["verify"]);
  return crypto.subtle.verify("HMAC", k, Uint8Array.from(hex.match(/../g)!, (h) => parseInt(h, 16)), body);
}

type Status = { id: string; status: string; errors?: { code: number; title?: string; error_data?: { details?: string } }[] };

Deno.serve(async (req) => {
  if (req.method === "GET") { // alta del webhook en Meta
    const q = new URL(req.url).searchParams, t = Deno.env.get("WA_VERIFY_TOKEN");
    return t && q.get("hub.verify_token") === t ? new Response(q.get("hub.challenge")) : new Response("forbidden", { status: 403 });
  }
  const body = new Uint8Array(await req.arrayBuffer());
  if (!await firmaValida(body, req.headers.get("x-hub-signature-256"))) return new Response("forbidden", { status: 403 });

  const msg = JSON.parse(new TextDecoder().decode(body)) as { entry?: { changes?: { value?: { statuses?: Status[] } }[] }[] };
  for (const s of (msg.entry ?? []).flatMap((e) => e.changes ?? []).flatMap((c) => c.value?.statuses ?? [])) {
    const e = s.errors?.[0];
    const { error } = await db.rpc("notify_wa_status", { p_message_id: s.id, p_status: s.status,
      p_error: e ? `${e.code}: ${e.error_data?.details ?? e.title ?? ""}` : null });
    if (error) return new Response("error", { status: 500 }); // Meta reintenta
  }
  return new Response("ok");
});
