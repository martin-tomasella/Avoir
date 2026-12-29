import { useState } from "react";
import { supabase } from "../lib/supabase";
import { useBrand } from "../lib/brand";
import { Logo } from "../components/Shell";

/** Paso obligatorio al entrar desde un link de invitación o de recuperación. */
export function SetPassword({ email, onDone }: { email: string; onDone: () => void }) {
  const [pass, setPass] = useState("");
  const [again, setAgain] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const brand = useBrand(true);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (pass.length < 8) return setErr("La contraseña tiene que tener al menos 8 caracteres.");
    if (pass !== again) return setErr("Las contraseñas no coinciden.");
    setBusy(true);
    setErr(null);
    const { error } = await supabase.auth.updateUser({ password: pass });
    setBusy(false);
    if (error) setErr(/weak|short|characters/i.test(error.message) ? "Esa contraseña es demasiado débil. Probá con una más larga." : error.message);
    else onDone();
  }

  return (
    <div className="login">
      <form className="login-box" onSubmit={submit}>
        <div className="login-brand"><Logo brand={brand} /><b>{brand.name || "Avoir"}</b></div>
        <h1>Definí tu contraseña</h1>
        <p className="sub">La vas a usar para ingresar como <b>{email}</b>.</p>
        <label htmlFor="np">Contraseña nueva</label>
        <input id="np" type="password" required minLength={8} value={pass} onChange={(e) => setPass(e.target.value)} autoComplete="new-password" autoFocus />
        <label htmlFor="np2">Repetila</label>
        <input id="np2" type="password" required value={again} onChange={(e) => setAgain(e.target.value)} autoComplete="new-password" />
        {err && <div className="err" role="alert">{err}</div>}
        <button className="btn primary block" disabled={busy} type="submit">{busy ? "Guardando…" : "Guardar y entrar"}</button>
      </form>
    </div>
  );
}
