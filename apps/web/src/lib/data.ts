import { supabase } from "./supabase";
import { freshness, latest, type Freshness } from "./telemetry";

export type LiveAsset = {
  asset_id: string;
  alias: string | null;
  person_name: string | null;
  cargo: string | null;
  group_name: string | null;
  ts: string | null;
  speed: number | null;
  lat: number | null;
  lon: number | null;
  attributes: Record<string, unknown> | null;
};

/** Lo que reporta la app en `kind:"status"` (battery 0–100, gps encendido, permisos). */
export type DeviceStatus = { battery?: number; gps?: boolean; permissions?: string; [k: string]: unknown };

export type Device = {
  id: string;
  asset_id: string | null;
  kind: "app" | "hardware";
  identifier: string;
  model: string | null;
  os: string | null;
  status: DeviceStatus;
  status_at: string | null;
  last_report_at: string | null;
};

export type State = Freshness | "alarm";

export const STATE_LABEL: Record<State, string> = {
  online: "En línea",
  recent: "Reciente",
  offline: "Sin reporte",
  alarm: "Alarma",
};

export type FleetAsset = LiveAsset & {
  name: string;
  device: Device | null;
  /** Último dato recibido: la posición más nueva o el último lote del equipo, lo que sea más reciente. */
  lastSeen: string | null;
  fresh: Freshness;
  state: State;
  alarmType: string | null;
};

export function assetName(a: { person_name?: string | null; alias?: string | null } | null | undefined): string {
  return a?.person_name || a?.alias || "Activo sin nombre";
}

export function buildFleet(assets: LiveAsset[], devices: Device[], alarms: Map<string, string>, now = Date.now()): FleetAsset[] {
  const byAsset = new Map(devices.filter((d) => d.asset_id).map((d) => [d.asset_id!, d]));
  return assets
    .map((a) => {
      const device = byAsset.get(a.asset_id) ?? null;
      const lastSeen = latest(a.ts, device?.last_report_at);
      const alarmType = alarms.get(a.asset_id) ?? null;
      const fresh = freshness(lastSeen, now);
      return {
        ...a,
        name: assetName(a),
        device,
        lastSeen,
        alarmType,
        fresh,
        state: alarmType ? "alarm" : fresh,
      } as FleetAsset;
    })
    .sort((x, y) => (y.lastSeen ?? "").localeCompare(x.lastSeen ?? ""));
}

export async function fetchLiveAssets(): Promise<LiveAsset[]> {
  const { data, error } = await supabase.from("asset_live").select("*");
  if (error) throw error;
  return (data ?? []) as unknown as LiveAsset[];
}

export async function fetchDevices(): Promise<Device[]> {
  const { data, error } = await supabase
    .from("device")
    .select("id,asset_id,kind,identifier,model,os,status,status_at,last_report_at")
    .eq("active", true);
  if (error) throw error;
  return (data ?? []) as unknown as Device[];
}

/** asset_id → tipo de la alarma abierta (pánico gana sobre el resto); `size` real va en `total`. */
export async function fetchOpenAlarms(): Promise<{ byAsset: Map<string, string>; total: number }> {
  const { data, error } = await supabase.from("alarm").select("asset_id,type").neq("status", "closed");
  if (error) throw error;
  const m = new Map<string, string>();
  for (const r of data ?? []) if (r.asset_id && !URGENT_ALARMS.includes(m.get(r.asset_id) ?? "")) m.set(r.asset_id, r.type);
  return { byAsset: m, total: data?.length ?? 0 };
}

/** Con vida en juego: suenan en la web y van arriba de todo. */
export const URGENT_ALARMS = ["panic", "silent_panic", "lone_worker_timeout", "fall_detected"];

export const ALARM_LABEL: Record<string, string> = {
  panic: "Pánico",
  overspeed: "Exceso de velocidad",
  geozone: "Geozona",
  lone_worker_timeout: "Hombre solo sin respuesta",
  fall_detected: "Posible caída",
  silent_panic: "Pánico silencioso",
  patrol_incomplete: "Ronda incompleta",
  patrol_not_started: "Ronda no iniciada",
  asset_not_seen: "Activo no visto",
  asset_out_of_zone: "Activo fuera de zona",
  shift_not_started: "Jornada no iniciada",
};

export const EVENT_LABEL: Record<string, string> = {
  shift_start: "Inicio de jornada",
  shift_end: "Fin de jornada",
  panic: "Pánico",
  geozone_enter: "Entrada a geozona",
  geozone_exit: "Salida de geozona",
  power_cut: "Corte de alimentación",
  input: "Entrada digital",
  sensor_temp: "Sensor de temperatura",
  sensor_hum: "Sensor de humedad",
};
