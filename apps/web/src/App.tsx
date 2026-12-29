import { lazy, Suspense, useEffect, useState } from "react";
import type { Session } from "@supabase/supabase-js";
import { AUTH_LINK, supabase } from "./lib/supabase";
import { Login } from "./auth/Login";
import { SetPassword } from "./auth/SetPassword";
import { Shell } from "./components/Shell";

const PublicTracking = lazy(() => import("./auth/PublicTracking").then((m) => ({ default: m.PublicTracking }))); // trae el mapa: solo si hace falta

export function App() {
  const [session, setSession] = useState<Session | null>(null);
  const [loading, setLoading] = useState(true);
  const [needPass, setNeedPass] = useState(AUTH_LINK);

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => {
      setSession(data.session);
      setLoading(false);
    });
    const { data: sub } = supabase.auth.onAuthStateChange((e, s) => {
      setSession(s);
      if (e === "PASSWORD_RECOVERY") setNeedPass(true);
    });
    return () => sub.subscription.unsubscribe();
  }, []);

  // Seguimiento público para el cliente final: no requiere sesión.
  const pub = location.hash.match(/^#\/s\/([0-9a-f]{36})$/);
  if (pub) return <Suspense fallback={<div className="loading" role="status">Cargando…</div>}><PublicTracking token={pub[1]} /></Suspense>;
  if (loading) return <div className="loading" role="status">Cargando…</div>;
  if (!session) return <Login />;
  if (needPass) return <SetPassword email={session.user.email ?? ""} onDone={() => setNeedPass(false)} />;
  return <Shell session={session} />;
}
