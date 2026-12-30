import { useEffect, useState, type FormEvent } from "react";
import { KeyRound, Webhook, Copy, RotateCcw, Plug } from "lucide-react";
import { supabase } from "../lib/supabase";
import { canUsers, errText, useMe } from "../lib/me";
import { ago } from "../lib/telemetry";
import { Empty, PageHead } from "../components/ui";

type Key = { id: string; name: string; prefix: string; created_at: string; last_used_at: string | null; revoked_at: string | null; can_notify: boolean };
type Sub = { id: string; url: string; events: string[]; secret: string; active: boolean; created_at: string };
type Delivery = { id: number; subscription_id: string; event: string; status: string; attempt: number; response_code: number | null; created_at: string; sent_at: string | null };

const EVENTS: [string, string][] = [
  ["alarm.created", "Alarma creada"], ["alarm.closed", "Alarma cerrada"], ["visit.completed", "Visita completada"],
  ["task.completed", "Tarea completada"], ["form.submitted", "Formulario enviado"],
  ["workday.started", "Inicio de jornada"], ["workday.ended", "Fin de jornada"],
];
const STATUS: Record<string, string> = { pending: "En cola", ok: "Entregado", failed: "Reintentando", dead: "Falló" };
const API = `${import.meta.env.VITE_SUPABASE_URL}/functions/v1/api-v1`;

export default function IntegrationsScreen() {
  const me = useMe();
  const [keys, setKeys] = useState<Key[]>([]);
  const [subs, setSubs] = useState<Sub[]>([]);
  const [dels, setDels] = useState<Delivery[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [shown, setShown] = useState<{ label: string; value: string } | null>(null);
  const [keyName, setKeyName] = useState("");
  const [canNotify, setCanNotify] = useState(false);
  const [url, setUrl] = useState("");
  const [events, setEvents] = useState<string[]>(["alarm.created"]);

  function load() {
    supabase.from("api_key").select("id,name,prefix,created_at,last_used_at,revoked_at,can_notify").order("created_at", { ascending: false })
      .then(({ data }) => setKeys((data ?? []) as unknown as Key[]));
    supabase.from("webhook_subscription").select("*").order("created_at", { ascending: false })
      .then(({ data }) => setSubs((data ?? []) as Sub[]));
    supabase.from("webhook_delivery").select("id,subscription_id,event,status,attempt,response_code,created_at,sent_at")
      .order("id", { ascending: false }).limit(50).then(({ data }) => setDels((data ?? []) as Delivery[]));
  }
  useEffect(load, []);

  if (me.role && !canUsers(me.role)) {
    return <div className="page narrow"><Empty icon={Plug} title="Solo administradores">Pedile a un administrador de tu empresa que configure las integraciones.</Empty></div>;
  }

  async function createKey(e: FormEvent) {
    e.preventDefault();
    const { data, error } = await supabase.rpc("api_key_create", { p_name: keyName, p_can_notify: canNotify } as never);
    if (error) return setErr(errText(error));
    setShown({ label: "Clave de API (se muestra una sola vez)", value: (data as { key: string }).key });
    setKeyName(""); setCanNotify(false); setErr(null); load();
  }
  async function revoke(k: Key) {
    if (!confirm(`¿Revocar la clave "${k.name}"? Las integraciones que la usen dejan de funcionar.`)) return;
    const { error } = await supabase.rpc("api_key_revoke", { p_id: k.id });
    if (error) setErr(errText(error)); else load();
  }
  async function createSub(e: FormEvent) {
    e.preventDefault();
    if (!/^https:\/\//.test(url)) return setErr("La URL tiene que empezar con https://");
    if (!events.length) return setErr("Elegí al menos un evento.");
    const { data, error } = await supabase.rpc("webhook_create", { p_url: url, p_events: events });
    if (error) return setErr(errText(error));
    setShown({ label: "Secreto para validar la firma X-Signature", value: (data as { secret: string }).secret });
    setUrl(""); setErr(null); load();
  }
  async function toggle(s: Sub) {
    const { error } = await supabase.from("webhook_subscription").update({ active: !s.active }).eq("id", s.id);
    if (error) setErr(errText(error)); else load();
  }
  async function retry(d: Delivery) {
    const { error } = await supabase.rpc("webhook_retry", { p_delivery: d.id });
    if (error) setErr(errText(error)); else load();
  }

  const subUrl = (id: string) => subs.find((s) => s.id === id)?.url ?? "";
  return (
    <div className="page narrow">
      <PageHead title="Integraciones" sub="Conectá Avoir con tu ERP, CRM o cualquier sistema: consultas por API y avisos automáticos por webhook." />
      {err && <div className="inline-err" role="alert">{err}</div>}
      {shown && (
        <div className="card" role="status">
          <b>{shown.label}</b>
          <div className="toolbar" style={{ marginTop: 8 }}>
            <code style={{ wordBreak: "break-all" }}>{shown.value}</code>
            <button className="btn sm" onClick={() => navigator.clipboard.writeText(shown.value)}><Copy size={14} /> Copiar</button>
            <button className="btn sm ghost" onClick={() => setShown(null)}>Listo, la guardé</button>
          </div>
        </div>
      )}

      <section className="card" aria-labelledby="h-keys">
        <h2 id="h-keys"><KeyRound size={18} /> Claves de API</h2>
        <p className="hint">Base: <code>{API}</code> · Documentación: <a href={`${API}/v1/openapi.json`} target="_blank" rel="noreferrer">openapi.json</a> ·
          Ejemplo: <code>curl -H "Authorization: Bearer av_live_…" {API}/v1/positions/last</code></p>
        <form className="toolbar" onSubmit={createKey} style={{ margin: "12px 0" }}>
          <label className="field">Nombre de la integración
            <input value={keyName} onChange={(e) => setKeyName(e.target.value)} placeholder="ERP Tango" minLength={2} maxLength={60} required />
          </label>
          <label style={{ display: "flex", gap: 6, alignItems: "center" }}>
            <input type="checkbox" checked={canNotify} onChange={(e) => setCanNotify(e.target.checked)} />Puede enviar avisos a tus contactos
          </label>
          <button className="btn primary" type="submit">Crear clave</button>
        </form>
        {keys.length ? (
          <div className="tbl-wrap"><table className="tbl">
            <thead><tr><th>Nombre</th><th>Clave</th><th>Creada</th><th>Último uso</th><th /></tr></thead>
            <tbody>{keys.map((k) => (
              <tr key={k.id}>
                <td>{k.name}{k.can_notify && <span className="hint"> · envía avisos</span>}</td><td><code>{k.prefix}…</code></td><td>{ago(k.created_at)}</td>
                <td>{k.last_used_at ? ago(k.last_used_at) : "Nunca"}</td>
                <td className="r">{k.revoked_at ? <span className="hint">Revocada</span> : <button className="btn sm ghost danger-t" onClick={() => revoke(k)}>Revocar</button>}</td>
              </tr>))}
            </tbody></table></div>
        ) : <p className="hint">Todavía no hay claves.</p>}
      </section>

      <section className="card" aria-labelledby="h-wh">
        <h2 id="h-wh"><Webhook size={18} /> Webhooks</h2>
        <p className="hint">Avoir hace un POST a tu URL con el evento en JSON y la firma <code>X-Signature: sha256=…</code> (HMAC del cuerpo con el secreto).
          Si tu sistema no responde 2xx, reintenta a 1, 5 y 30 minutos y a las 2 horas; después pausa la suscripción.</p>
        <form onSubmit={createSub} style={{ margin: "12px 0", display: "grid", gap: 10 }}>
          <label className="field">URL de destino
            <input type="url" value={url} onChange={(e) => setUrl(e.target.value)} placeholder="https://mi-sistema.com/avoir" required />
          </label>
          <fieldset className="toolbar" style={{ border: 0, padding: 0 }}>
            <legend className="hint">Eventos</legend>
            {EVENTS.map(([k, label]) => (
              <label key={k} style={{ display: "flex", gap: 6, alignItems: "center" }}>
                <input type="checkbox" checked={events.includes(k)}
                  onChange={(e) => setEvents(e.target.checked ? [...events, k] : events.filter((x) => x !== k))} />{label}
              </label>
            ))}
          </fieldset>
          <div><button className="btn primary" type="submit">Agregar webhook</button></div>
        </form>
        {subs.length ? (
          <div className="tbl-wrap"><table className="tbl">
            <thead><tr><th>URL</th><th>Eventos</th><th>Estado</th></tr></thead>
            <tbody>{subs.map((s) => (
              <tr key={s.id}>
                <td style={{ wordBreak: "break-all" }}>{s.url}</td>
                <td>{s.events.map((e) => EVENTS.find(([k]) => k === e)?.[1] ?? e).join(", ")}</td>
                <td><button className="btn sm" onClick={() => toggle(s)}>{s.active ? "Activo · pausar" : "Pausado · activar"}</button></td>
              </tr>))}
            </tbody></table></div>
        ) : <p className="hint">Todavía no hay webhooks.</p>}
      </section>

      <section className="card" aria-labelledby="h-del">
        <h2 id="h-del">Últimas entregas</h2>
        {dels.length ? (
          <div className="tbl-wrap"><table className="tbl">
            <thead><tr><th>Evento</th><th>Destino</th><th>Estado</th><th>Respuesta</th><th>Cuándo</th><th /></tr></thead>
            <tbody>{dels.map((d) => (
              <tr key={d.id}>
                <td>{EVENTS.find(([k]) => k === d.event)?.[1] ?? d.event}</td>
                <td style={{ wordBreak: "break-all" }} className="hint">{subUrl(d.subscription_id)}</td>
                <td>{STATUS[d.status] ?? d.status}{d.attempt > 1 ? ` (${d.attempt} intentos)` : ""}</td>
                <td>{d.response_code ?? "—"}</td>
                <td>{ago(d.sent_at ?? d.created_at)}</td>
                <td className="r">{d.status !== "ok" && <button className="btn sm ghost" onClick={() => retry(d)}><RotateCcw size={14} /> Reenviar</button>}</td>
              </tr>))}
            </tbody></table></div>
        ) : <p className="hint">Sin entregas todavía.</p>}
      </section>
    </div>
  );
}
