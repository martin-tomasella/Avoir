import { createClient, navigatorLock } from "@supabase/supabase-js";
import type { Database } from "./database.types";

const url = import.meta.env.VITE_SUPABASE_URL as string;
const key = import.meta.env.VITE_SUPABASE_ANON_KEY as string;

if (!url || !key) {
  // No reventamos la app: mostramos un aviso claro en consola.
  console.error("Faltan VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY (ver .env.example)");
}

/** Se lee antes de crear el cliente, que consume el hash del link: invitación o recuperación → definir contraseña. */
export const AUTH_LINK = /[#&]type=(invite|recovery)\b/.test(location.hash);

/**
 * Lock de la sesión entre pestañas con espera máxima. Sin esto, una pestaña congelada por
 * Chrome (en segundo plano días) retiene el lock y las demás quedan para siempre en
 * "Cargando..." al renovar el token vencido. Pasados 5 s se sigue sin el lock: la pestaña
 * congelada no corre, así que no compite por la renovación.
 */
const LOCK_WAIT_MS = 5000;
export async function sessionLock<R>(name: string, timeout: number, fn: () => Promise<R>): Promise<R> {
  try {
    return await navigatorLock(name, timeout < 0 ? LOCK_WAIT_MS : timeout, fn);
  } catch (e) {
    // auth-js 2.65 rechaza con un AbortError del navegador al vencer la espera (no con isAcquireTimeout).
    const err = e as { isAcquireTimeout?: boolean; name?: string };
    if (err.isAcquireTimeout || err.name === "AbortError") return fn();
    throw e;
  }
}

export const supabase = createClient<Database>(url, key, {
  auth: { persistSession: true, autoRefreshToken: true, lock: sessionLock },
});

/** Override del estilo de mapa; vacío = OpenFreeMap (ver lib/map.ts). */
export const MAP_STYLE = (import.meta.env.VITE_MAP_STYLE as string) || "";

export const COLLECTOR_URL =
  (import.meta.env.VITE_COLLECTOR_URL as string) ||
  "https://auxiliares007-avoir-colector.z8ixjp.easypanel.host";
