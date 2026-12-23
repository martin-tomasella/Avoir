import { useEffect, useState, type FormEvent } from "react";
import { Palette } from "lucide-react";
import { supabase } from "../lib/supabase";
import { canUsers, errText, useMe } from "../lib/me";
import { Empty, PageHead } from "../components/ui";

type Branding = { name?: string; logo_url?: string; accent?: string; domain?: string };

/** AV-09 — Marca blanca: logo, color, nombre y dominio propio para revendedores. */
export default function BrandingScreen() {
  const me = useMe();
  const [b, setB] = useState<Branding>({});
  const [msg, setMsg] = useState<string | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    supabase.from("company").select("settings").limit(1).maybeSingle()
      .then(({ data }) => setB(((data?.settings as { branding?: Branding } | null)?.branding) ?? {}));
  }, []);
  if (me.role && !canUsers(me.role)) return <div className="page narrow"><Empty icon={Palette} title="Solo administradores" /></div>;

  async function save(e: FormEvent) {
    e.preventDefault();
    const { error } = await supabase.rpc("company_branding_set", { p_branding: b });
    if (error) return setErr(errText(error));
    setErr(null); setMsg("Guardado. Recargá la página para ver la marca aplicada.");
  }
  return (
    <div className="page narrow">
      <PageHead title="Marca" sub="Usá Avoir con la marca de tu empresa: tu logo, tu color y tu nombre en la web y en la app. Con dominio propio, el login también aparece con tu marca." />
      {err && <div className="inline-err" role="alert">{err}</div>}
      {msg && <div className="card" role="status">{msg}</div>}
      <form className="card" onSubmit={save} style={{ display: "grid", gap: 12 }}>
        <label className="field">Nombre del producto<input value={b.name ?? ""} onChange={(e) => setB({ ...b, name: e.target.value })} placeholder="Seguimiento Acme" /></label>
        <label className="field">Logo (URL https de una imagen cuadrada)<input type="url" value={b.logo_url ?? ""} onChange={(e) => setB({ ...b, logo_url: e.target.value })} placeholder="https://acme.com/logo.png" /></label>
        <label className="field">Color principal<input type="color" value={b.accent ?? "#2f80ed"} onChange={(e) => setB({ ...b, accent: e.target.value })} /></label>
        <label className="field">Dominio propio (opcional)<input value={b.domain ?? ""} onChange={(e) => setB({ ...b, domain: e.target.value })} placeholder="seguimiento.acme.com" />
          <span className="hint">Creá un registro CNAME de ese dominio apuntando al servidor de Avoir; el soporte lo habilita del lado del servidor.</span></label>
        <div className="toolbar">
          {b.logo_url && <img src={b.logo_url} alt="Vista previa del logo" width={40} height={40} style={{ borderRadius: 8, objectFit: "contain" }} />}
          <b style={{ color: b.accent }}>{b.name || "Avoir"}</b>
        </div>
        <div><button className="btn primary" type="submit">Guardar</button></div>
      </form>
    </div>
  );
}
