import { useEffect, useState } from "react";
import { Users, UserPlus, X, Lock, Search, MailCheck } from "lucide-react";
import { supabase } from "../lib/supabase";
import { canUsers, errText, useMe, ROLE_LABEL, type Role } from "../lib/me";
import { Empty, PageHead } from "../components/ui";

type User = { id: string; full_name: string | null; email: string | null; role: Role; active: boolean; created_at: string };
const ASSIGNABLE: Role[] = ["admin", "subadmin", "operator", "agent"];
const ROLE_HINT: Record<string, string> = {
  admin: "Todo, incluidos usuarios.", subadmin: "Configura activos, zonas, jornadas y formularios.",
  operator: "Monitorea el mapa y las alarmas, y gestiona tareas.", agent: "Usa la app en campo.",
};
const INVITE_ERR: Record<string, string> = {
  already_registered: "Ese correo ya tiene una cuenta.", bad_email: "El correo no es válido.", bad_full_name: "Falta el nombre.",
  bad_role: "Rol no válido.", forbidden: "Solo un administrador activo puede invitar.", bad_company: "Tu usuario no tiene empresa asignada.",
  origin_not_allowed: "Esta dirección web no está habilitada para invitar.",
};

export default function UsersScreen() {
  const me = useMe();
  const admin = canUsers(me.role);
  const [rows, setRows] = useState<User[] | null>(null);
  const [err, setErr] = useState<string | null>(null);
  const [q, setQ] = useState("");
  const [inviting, setInviting] = useState(false);
  const [sent, setSent] = useState<string | null>(null);

  async function load() {
    let req = supabase.from("app_user").select("id,full_name,email,role,active,created_at").order("full_name");
    if (me.company_id) req = req.eq("company_id", me.company_id);
    const { data, error } = await req;
    setErr(errText(error));
    setRows(data ?? []);
  }
  useEffect(() => { load(); }, [me.company_id]);

  async function update(u: User, p: Partial<Pick<User, "role" | "active">>) {
    if (p.active === false && !confirm(`¿Desactivar a ${u.full_name || u.email}? No va a poder ingresar a la web ni a la app.`)) return;
    const { error } = await supabase.from("app_user").update(p).eq("id", u.id);
    setErr(errText(error));
    load();
  }

  const list = (rows ?? []).filter((u) => !q || `${u.full_name ?? ""} ${u.email ?? ""}`.toLowerCase().includes(q.toLowerCase()));

  return (
    <div className="page">
      <PageHead title="Usuarios" sub={rows ? `${rows.filter((u) => u.active).length} activos · quién entra a la web y a la app` : "Cargando…"}>
        {admin && <button className="btn primary" onClick={() => { setInviting(true); setSent(null); }}><UserPlus size={15} /> Invitar usuario</button>}
      </PageHead>
      {err && <div className="inline-err" role="alert">{err}</div>}
      {sent && <p className="ro-note" role="status"><MailCheck size={14} aria-hidden="true" /> Invitación enviada a {sent}. Al abrir el link define su contraseña.</p>}
      {!admin && me.role && <p className="ro-note"><Lock size={14} aria-hidden="true" /> Solo lectura: los usuarios los administra un administrador.</p>}
      <div className={inviting ? "split" : ""}>
        <section className="card">
          <div className="filters" style={{ marginBottom: "var(--s3)" }}>
            <label className="search">
              <Search size={15} aria-hidden="true" />
              <input type="search" placeholder="Buscar nombre o correo" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Buscar usuario" />
            </label>
          </div>
          {rows && !list.length ? <Empty icon={Users} title={rows.length ? "Nadie coincide" : "Sin usuarios"}>{rows.length ? "Probá con otro texto." : "Invitá al primero."}</Empty> : (
            <div className="tbl-wrap">
              <table className="tbl">
                <thead><tr><th>Usuario</th><th>Rol</th><th>Activo</th><th>Alta</th></tr></thead>
                <tbody>
                  {list.map((u) => {
                    const self = u.id === me.id;
                    const locked = !admin || self || u.role === "super_admin";
                    return (
                      <tr key={u.id} className={u.active ? "" : "dim"}>
                        <td><b>{u.full_name || "Sin nombre"}</b>{self && <span className="muted"> (vos)</span>}<div className="small muted">{u.email ?? "—"}</div></td>
                        <td>{locked ? ROLE_LABEL[u.role] : (
                          <select value={u.role} onChange={(e) => update(u, { role: e.target.value as Role })} aria-label={`Rol de ${u.full_name || u.email}`}>
                            {ASSIGNABLE.map((r) => <option key={r} value={r}>{ROLE_LABEL[r]}</option>)}
                          </select>
                        )}</td>
                        <td>{locked ? (u.active ? "Sí" : <span className="tag t-off">Inactivo</span>) : (
                          <label className="chk"><input type="checkbox" checked={u.active} onChange={(e) => update(u, { active: e.target.checked })} /> {u.active ? "Sí" : "No"}</label>
                        )}</td>
                        <td className="num">{new Date(u.created_at).toLocaleDateString("es-AR")}</td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </section>
        {inviting && <Invite onClose={() => setInviting(false)} onSent={(e) => { setSent(e); setInviting(false); load(); }} />}
      </div>
    </div>
  );
}

function Invite({ onClose, onSent }: { onClose: () => void; onSent: (email: string) => void }) {
  const [email, setEmail] = useState("");
  const [name, setName] = useState("");
  const [role, setRole] = useState<Role>("agent");
  const [busy, setBusy] = useState(false);
  const [err, setErr] = useState<string | null>(null);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setErr(null);
    const { error } = await supabase.functions.invoke("invite-user", { body: { email: email.trim(), full_name: name.trim(), role } });
    setBusy(false);
    if (!error) return onSent(email.trim());
    // FunctionsHttpError trae la respuesta: {error: "<código>"}
    const code = await (error as { context?: Response }).context?.json?.().then((b: { error?: string }) => b.error, () => null);
    setErr((code && INVITE_ERR[code]) || `No se pudo invitar${code ? ` (${code})` : ""}. Si persiste, revisá que la función invite-user esté desplegada.`);
  }

  return (
    <aside className="card editor" aria-label="Invitar usuario">
      <header>
        <div><h2>Invitar usuario</h2><p>Le llega un correo con un link para definir su contraseña.</p></div>
        <button className="icon-btn" onClick={onClose} aria-label="Cerrar"><X size={16} /></button>
      </header>
      <form className="form" onSubmit={submit}>
        <label className="field"><span>Correo</span><input type="email" value={email} onChange={(e) => setEmail(e.target.value)} required maxLength={254} autoFocus autoComplete="off" /></label>
        <label className="field"><span>Nombre y apellido</span><input value={name} onChange={(e) => setName(e.target.value)} required maxLength={120} /></label>
        <label className="field"><span>Rol</span>
          <select value={role} onChange={(e) => setRole(e.target.value as Role)}>
            {ASSIGNABLE.map((r) => <option key={r} value={r}>{ROLE_LABEL[r]}</option>)}
          </select>
          <span className="hint">{ROLE_HINT[role]}</span>
        </label>
        {err && <div className="inline-err" role="alert">{err}</div>}
        <div className="actions">
          <button className="btn primary" disabled={busy || !email.trim() || !name.trim()}>{busy ? "Enviando…" : "Enviar invitación"}</button>
          <button type="button" className="btn ghost" onClick={onClose}>Cancelar</button>
        </div>
      </form>
    </aside>
  );
}
