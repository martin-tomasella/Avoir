// notify-dispatch — envía los avisos pendientes por WhatsApp o email (NC-01).
// La despierta private.notify() al encolar y pg_cron cada minuto para reintentos. Llamarla de más no hace daño.
// Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (las inyecta Supabase) y, según lo que esté contratado:
//   WhatsApp Cloud API: WA_PHONE_ID, WA_TOKEN. Con el número de prueba de Meta, WA_TEST_TEMPLATE=hello_world
//   manda esa plantilla en lugar de las propias (que Meta tiene que aprobar).
//   Email (Resend): RESEND_API_KEY, NOTIFY_FROM.
import { createClient } from "jsr:@supabase/supabase-js@2";

const env = (k: string) => Deno.env.get(k) || undefined;
const db = createClient(env("SUPABASE_URL")!, env("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
type Aviso = { id: number; canal: "whatsapp" | "email"; telefono: string | null; email: string | null; plantilla: string;
  titulo: string; detalle: string; url: string | null; empresa: string; marca: string | null; hora: string };
type Res = { ok: boolean; id?: string; error?: string; retry?: boolean };

const temporal = (status: number) => status === 429 || status >= 500;
// Los parámetros de plantilla no admiten saltos de línea, tabulaciones ni más de 4 espacios seguidos.
const param = (s: string) => ({ type: "text", text: s.replace(/\s+/g, " ").trim().slice(0, 900) || "-" });
const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]!);

async function whatsapp(a: Aviso): Promise<Res> {
  const phone = env("WA_PHONE_ID"), token = env("WA_TOKEN"), test = env("WA_TEST_TEMPLATE");
  if (!phone || !token) return { ok: false, error: "WhatsApp sin configurar" };
  const template = test
    ? { name: test, language: { code: "en_US" } }
    : { name: a.plantilla, language: { code: "es_AR" },
        components: [{ type: "body", parameters: [a.titulo, a.detalle, a.hora, a.empresa].map(param) }] };
  const r = await fetch(`https://graph.facebook.com/v26.0/${phone}/messages`, {
    method: "POST", signal: AbortSignal.timeout(10_000),
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ messaging_product: "whatsapp", to: a.telefono!.slice(1), type: "template", template }),
  });
  const b = await r.json().catch(() => null);
  if (r.ok && b?.messages?.[0]?.id) return { ok: true, id: b.messages[0].id };
  return { ok: false, retry: temporal(r.status), error: `${b?.error?.code ?? r.status}: ${b?.error?.error_data?.details ?? b?.error?.message ?? "sin detalle"}` };
}

// El remitente lleva el nombre de la marca del cliente; la dirección sigue siendo la verificada.
const from = (marca: string | null) => {
  const base = env("NOTIFY_FROM") ?? "Avoir <onboarding@resend.dev>", name = marca?.replace(/["<>\\\r\n]/g, "").trim();
  return name ? `"${name}" <${base.match(/<(.+)>/)?.[1] ?? base}>` : base;
};

async function email(a: Aviso): Promise<Res> {
  const key = env("RESEND_API_KEY");
  if (!key) return { ok: false, error: "Email sin configurar" };
  // Los links del detalle (mapa) quedan clicables.
  const detalle = esc(a.detalle).replace(/https:\/\/[^\s<]+/g, (u) => `<a href="${u}">${u}</a>`);
  const r = await fetch("https://api.resend.com/emails", {
    method: "POST", signal: AbortSignal.timeout(10_000),
    // Idempotencia: si se corta después de enviar, el reintento no duplica el mail.
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json", "Idempotency-Key": `avoir-aviso-${a.id}` },
    body: JSON.stringify({
      from: from(a.marca), to: [a.email], subject: `${a.titulo} · ${a.empresa}`,
      html: `<h2>${esc(a.titulo)}</h2><p>${detalle}</p><p>${esc(a.hora)} · ${esc(a.empresa)}</p>${a.url ? `<p><a href="${esc(a.url)}">Abrir en ${esc(a.marca ?? "Avoir")}</a></p>` : ""}`,
    }),
  });
  const b = await r.json().catch(() => null);
  return r.ok ? { ok: true, id: b?.id } : { ok: false, retry: temporal(r.status), error: `${r.status}: ${b?.message ?? "sin detalle"}` };
}

async function send(a: Aviso) {
  const res = await (a.canal === "whatsapp" ? whatsapp(a) : email(a))
    .catch((e): Res => ({ ok: false, retry: true, error: String(e) }));
  const { error } = await db.rpc("notify_mark", { p_id: a.id, p_ok: res.ok, p_message_id: res.id ?? null, p_error: res.error ?? null, p_retry: res.retry ?? false });
  if (error) console.error("notify_mark", a.id, error.message);
  return res.ok;
}

Deno.serve(async () => {
  let enviados = 0, fallidos = 0;
  // Dos vueltas: la segunda toma los que pasaron de WhatsApp a email recién.
  for (let i = 0; i < 2; i++) {
    const { data, error } = await db.rpc("notify_take", { p_limit: 50 });
    if (error) return Response.json({ error: error.message }, { status: 500 });
    if (!(data as Aviso[]).length) break;
    const res = await Promise.all((data as Aviso[]).map(send));
    enviados += res.filter(Boolean).length;
    fallidos += res.filter((x) => !x).length;
  }
  return Response.json({ enviados, fallidos });
});
