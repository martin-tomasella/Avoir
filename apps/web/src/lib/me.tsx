import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { supabase } from "./supabase";
import type { Database } from "./database.types";

export type Role = Database["public"]["Enums"]["user_role"];
export type Me = { id: string; company_id: string | null; role: Role | null };

export const ROLE_LABEL: Record<Role, string> = {
  super_admin: "Super admin", admin: "Administrador", subadmin: "Subadministrador",
  operator: "Operador de monitoreo", agent: "Agente de campo",
};

// Lo que permite la RLS (0007); la UI solo oculta lo que el servidor igual rechazaría.
export const canConfig = (r: Role | null) => r === "admin" || r === "subadmin" || r === "super_admin";
export const canTasks = (r: Role | null) => canConfig(r) || r === "operator";
export const canUsers = (r: Role | null) => r === "admin" || r === "super_admin";

const Ctx = createContext<Me>({ id: "", company_id: null, role: null });
export const useMe = () => useContext(Ctx);

/** Rol y empresa del usuario logueado (app_user). Mientras carga, role = null: sin acciones de escritura. */
export function MeProvider({ userId, children }: { userId: string; children: ReactNode }) {
  const [me, setMe] = useState<Me>({ id: userId, company_id: null, role: null });
  useEffect(() => {
    supabase.from("app_user").select("company_id,role,active").eq("id", userId).maybeSingle().then(({ data }) => {
      if (data) setMe({ id: userId, company_id: data.company_id, role: data.active ? data.role : null });
    });
  }, [userId]);
  return <Ctx.Provider value={me}>{children}</Ctx.Provider>;
}

/** Mensaje de error de Supabase en castellano para los casos comunes. */
export function errText(e: { message: string; code?: string } | null | undefined): string | null {
  if (!e) return null;
  if (e.code === "42501" || /row-level security|permission denied/i.test(e.message)) return "No tenés permiso para esta acción.";
  if (e.code === "23514") return "Hay un dato que no corresponde. Revisá los valores y probá de nuevo.";
  if (e.code === "23505") return "Ya existe un registro con esos datos.";
  return e.message;
}
