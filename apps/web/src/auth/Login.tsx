import { useState } from "react";
import { supabase } from "../lib/supabase";
import { useBrand } from "../lib/brand";
import { Logo } from "../components/Shell";

export function Login() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const brand = useBrand(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setErr(null);
    const { error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) setErr(error.message === "Invalid login credentials" ? "Correo o contraseña incorrectos." : error.message);
    setBusy(false);
  }

  return (
    <div className="login">
      <form className="login-box" onSubmit={submit}>
        <div className="login-brand">
          <Logo brand={brand} />
          <b>{brand.name || "Avoir"}</b>
        </div>
        <h1>Ingresar al centro de operaciones</h1>
        <p className="sub">Personal y recursos en campo, en vivo.</p>
        <label htmlFor="email">Correo</label>
        <input id="email" type="email" required value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="username" />
        <label htmlFor="pass">Contraseña</label>
        <input id="pass" type="password" required value={password} onChange={(e) => setPassword(e.target.value)} autoComplete="current-password" />
        {err && <div className="err" role="alert">{err}</div>}
        <button className="btn primary block" disabled={busy} type="submit">
          {busy ? "Ingresando…" : "Ingresar"}
        </button>
      </form>
    </div>
  );
}
