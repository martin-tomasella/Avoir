import { useEffect, useState } from "react";
import { supabase } from "../lib/supabase";

type AlarmRow = {
  id: string;
  type: string;
  status: string;
  description: string | null;
  event_ts: string;
  hits: number;
  asset: { person_name: string | null; alias: string | null } | null;
};

const STYLE: Record<string, string> = { attention: "crit", active: "warn", closed: "neu" };
const LABEL: Record<string, string> = { attention: "Atención", active: "Activa", closed: "Cerrada" };

const SELECT = "id,type,status,description,event_ts,hits,asset:asset_id(person_name,alias)";

// Beep corto sin archivos (WebAudio). El navegador puede bloquearlo si no hubo interacción previa.
let audio: AudioContext | null = null;
function beep() {
  audio ??= new AudioContext();
  audio.resume();
  const o = audio.createOscillator();
  const g = audio.createGain();
  o.frequency.value = 880;
  g.gain.value = 0.2;
  o.connect(g).connect(audio.destination);
  o.start();
  o.stop(audio.currentTime + 0.25);
}

export function AlarmsScreen() {
  const [rows, setRows] = useState<AlarmRow[]>([]);
  const [err, setErr] = useState<string | null>(null);

  function load() {
    supabase
      .from("alarm")
      .select(SELECT)
      .order("event_ts", { ascending: false })
      .limit(100)
      .then(({ data }) => setRows((data ?? []) as unknown as AlarmRow[]));
  }

  // Inserta o reemplaza una fila (trae el join con asset, que el payload de Realtime no incluye)
  async function upsertRow(id: string) {
    const { data } = await supabase.from("alarm").select(SELECT).eq("id", id).maybeSingle();
    if (!data) return;
    const row = data as unknown as AlarmRow;
    setRows((prev) => prev.some((r) => r.id === id) ? prev.map((r) => (r.id === id ? row : r)) : [row, ...prev]);
  }

  useEffect(() => {
    load();
    const ch = supabase
      .channel("alarms")
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "alarm" }, (p) => {
        if (p.new.type === "panic") beep();
        upsertRow(p.new.id);
      })
      .on("postgres_changes", { event: "UPDATE", schema: "public", table: "alarm" }, (p) => upsertRow(p.new.id))
      // SUBSCRIBED se repite tras cada reconexión: recargar para no perder lo ocurrido mientras tanto
      .subscribe((status) => { if (status === "SUBSCRIBED") load(); });
    return () => { supabase.removeChannel(ch); };
  }, []);

  async function close(id: string) {
    setErr(null);
    const { error } = await supabase
      .from("alarm")
      .update({ status: "closed", closed_at: new Date().toISOString() })
      .eq("id", id);
    if (error) setErr(error.message);
    else upsertRow(id);
  }

  return (
    <>
      <div className="ph">
        <div>
          <h1>Alarmero</h1>
          <div className="sub">Atención a personas (lone-worker) · asignación y cierre</div>
        </div>
      </div>
      <div className="wrap">
        {err && <div className="err">{err}</div>}
        <table className="tbl">
          <thead>
            <tr><th>Descripción</th><th>Activo</th><th>Tipo</th><th>Estado</th><th>Fecha</th><th /></tr>
          </thead>
          <tbody>
            {rows.length === 0 && (
              <tr><td colSpan={6} style={{ color: "var(--muted)" }}>Sin alarmas registradas.</td></tr>
            )}
            {rows.map((r) => {
              const panic = r.type === "panic" && r.status !== "closed";
              return (
              <tr key={r.id}>
                <td><b style={panic ? { color: "var(--red)" } : undefined}>{r.description ?? r.type}</b></td>
                <td>{r.asset?.person_name ?? r.asset?.alias ?? "—"}</td>
                <td>{r.type}{r.hits > 1 && <b> ×{r.hits}</b>}</td>
                <td><span className={"chip " + (panic ? "crit" : STYLE[r.status] ?? "neu")}><span className="d" />{LABEL[r.status] ?? r.status}</span></td>
                <td className="mono" style={{ color: "var(--muted)" }}>{new Date(r.event_ts).toLocaleString("es-AR")}</td>
                <td>{r.status !== "closed" && <button className="btn" onClick={() => close(r.id)}>Cerrar</button>}</td>
              </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </>
  );
}
