import { useEffect, useState } from "react";
import type { Session } from "@supabase/supabase-js";
import { AUTH_LINK, supabase } from "./lib/supabase";
import { Login } from "./auth/Login";
import { SetPassword } from "./auth/SetPassword";
import { Shell } from "./components/Shell";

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

  if (loading) return <div className="loading" role="status">Cargando…</div>;
  if (!session) return <Login />;
  if (needPass) return <SetPassword email={session.user.email ?? ""} onDone={() => setNeedPass(false)} />;
  return <Shell session={session} />;
}
