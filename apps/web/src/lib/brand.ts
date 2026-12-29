import { useEffect, useState } from "react";
import { supabase } from "./supabase";

export type Brand = { name?: string; logo_url?: string; accent?: string };

/** AV-09 — Marca del cliente: la de su empresa con sesión, la del dominio en el login. `{}` = Avoir. */
export function useBrand(session: boolean): Brand {
  const [brand, setBrand] = useState<Brand>({});
  useEffect(() => {
    (session ? supabase.rpc("my_branding" as never) : supabase.rpc("public_branding", { p_host: location.hostname })).then(({ data }) => {
      const b = data as Brand | null;
      if (!b) return;
      setBrand(b);
      if (b.accent) document.documentElement.style.setProperty("--accent", b.accent);
    });
  }, [session]);
  return brand;
}
