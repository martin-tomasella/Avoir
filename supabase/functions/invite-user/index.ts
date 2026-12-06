// invite-user — un admin activo invita a alguien de su empresa por email.
// Env: SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (las inyecta Supabase al desplegar).
import { createClient } from "jsr:@supabase/supabase-js@2";

const ALLOWED = ["https://avoir-seven.vercel.app", "https://auxiliares007-avoir-web.z8ixjp.easypanel.host", "http://localhost:5173"];
const ROLES = ["operator", "agent", "subadmin", "admin"];
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function cors(origin: string | null): Record<string, string> {
  const h: Record<string, string> = { "Vary": "Origin" };
  if (origin && ALLOWED.includes(origin)) {
    h["Access-Control-Allow-Origin"] = origin;
    h["Access-Control-Allow-Headers"] = "authorization, x-client-info, apikey, content-type";
    h["Access-Control-Allow-Methods"] = "POST, OPTIONS";
  }
  return h;
}

Deno.serve(async (req) => {
  const origin = req.headers.get("origin");
  const h = cors(origin);
  const reply = (status: number, body: unknown) =>
    new Response(JSON.stringify(body), { status, headers: { ...h, "Content-Type": "application/json" } });

  if (origin && !ALLOWED.includes(origin)) return reply(403, { error: "origin_not_allowed" });
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: h });
  if (req.method !== "POST") return reply(405, { error: "method_not_allowed" });

  const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // 1. Quién llama: JWT válido y admin activo (o super_admin) en app_user.
  const jwt = req.headers.get("authorization")?.replace(/^Bearer\s+/i, "");
  if (!jwt) return reply(401, { error: "unauthorized" });
  const { data: who, error: whoErr } = await admin.auth.getUser(jwt);
  if (whoErr || !who.user) return reply(401, { error: "unauthorized" });
  const { data: caller } = await admin.from("app_user").select("company_id, role, active").eq("id", who.user.id).maybeSingle();
  if (!caller?.active || !["admin", "super_admin"].includes(caller.role)) return reply(403, { error: "forbidden" });

  // 2. Entrada.
  let body: Record<string, unknown>;
  try { body = await req.json(); } catch { return reply(400, { error: "bad_json" }); }
  const email = typeof body.email === "string" ? body.email.trim().toLowerCase() : "";
  const fullName = typeof body.full_name === "string" ? body.full_name.trim() : "";
  const role = typeof body.role === "string" ? body.role : "";
  if (!EMAIL.test(email) || email.length > 254) return reply(400, { error: "bad_email" });
  if (!fullName || fullName.length > 120) return reply(400, { error: "bad_full_name" });
  if (!ROLES.includes(role)) return reply(400, { error: "bad_role" });
  // super_admin no tiene empresa propia: tiene que indicarla.
  const companyId = caller.role === "super_admin" ? body.company_id : caller.company_id;
  if (typeof companyId !== "string" || !UUID.test(companyId)) return reply(400, { error: "bad_company" });

  // 3. Invitación (manda el mail) y perfil.
  const redirectTo = origin && ALLOWED.includes(origin) ? origin : ALLOWED[0];
  const { data: inv, error: invErr } = await admin.auth.admin.inviteUserByEmail(email, { redirectTo, data: { full_name: fullName } });
  if (invErr || !inv.user) {
    const exists = /already|registered|exists/i.test(invErr?.message ?? "");
    return reply(exists ? 409 : 502, { error: exists ? "already_registered" : "invite_failed" });
  }
  const { error: insErr } = await admin.from("app_user")
    .insert({ id: inv.user.id, company_id: companyId, full_name: fullName, email, role, active: true });
  if (insErr) {
    await admin.auth.admin.deleteUser(inv.user.id); // sin perfil no sirve: deshacer la invitación
    return reply(500, { error: "profile_failed" });
  }
  return reply(200, { id: inv.user.id, email });
});
