import { useEffect, useState } from "react";
import { BellRing, Send, RefreshCw } from "lucide-react";
import { canConfig, errText, useMe } from "../lib/me";
import { Crud, Tag, db, fmtDateTime, useRefs, type Row } from "../components/Crud";
import { supabase } from "../lib/supabase";
import { Empty } from "../components/ui";

const TIPOS: [string, string][] = [
  ["panico", "Pánico"], ["alarma", "Alarmas"], ["normalizacion", "Alarma cerrada"],
  ["llegada", "Llegadas"], ["vencimiento", "Vencimientos"], ["reporte", "Reportes y resumen diario"],
];
const SEV: [string, string][] = [["1", "Todo"], ["2", "Importante y urgente"], ["3", "Solo urgente (pánico, hombre solo, caída)"]];
const TIPO = Object.fromEntries(TIPOS);

type Aviso = { id: number; titulo: string; tipo: string; nombre: string | null; telefono: string | null; email: string | null;
  canal: string; estado: string; error: string | null; error_whatsapp: string | null; created_at: string };

/** Lo que pasó con un aviso, en palabras. */
export function estadoAviso(a: Pick<Aviso, "canal" | "estado" | "error_whatsapp">): { text: string; tone: "online" | "recent" | "offline" | "alarm" } {
  const via = a.canal === "whatsapp" ? "WhatsApp" : "Email";
  if (a.canal === "email" && a.error_whatsapp && a.estado === "enviado") return { text: "WhatsApp falló → email enviado", tone: "recent" };
  if (a.estado === "pendiente") return { text: "Enviando", tone: "offline" };
  if (a.estado === "fallido") return { text: a.canal === "email" && a.error_whatsapp ? "Fallaron WhatsApp y email" : `${via} falló`, tone: "alarm" };
  return { text: `${via} ${a.estado === "leido" ? "leído" : a.estado}`, tone: "online" };
}

/** NC-01 — A quién avisa Avoir, por dónde, y qué pasó con cada aviso. */
export default function AvisosScreen() {
  const me = useMe();
  const refs = useRefs([]);
  if (me.role && !canConfig(me.role)) {
    return <div className="page narrow"><Empty icon={BellRing} title="Solo administradores">Pedile a un administrador de tu empresa que configure los avisos.</Empty></div>;
  }
  return (
    <>
      <Crud
        table="contactos_aviso" title="Avisos"
        sub="Quién se entera cuando pasa algo. Sale por WhatsApp; si no llega o no hay número, por email. El pánico y las alarmas de hombre solo avisan a cualquier hora."
        icon={BellRing} edit={canConfig(me.role)} refs={refs} newLabel="Nuevo contacto" order={["nombre", true]}
        defaults={{ severidad_min: 2, tipos: [], horario_desde: "00:00", horario_hasta: "23:59", activo: true }}
        search={(r) => `${r.nombre} ${r.telefono ?? ""} ${r.email ?? ""}`}
        empty="Cargá al menos un contacto: sin contactos, las alarmas solo se ven en esta web."
        fields={[
          { key: "nombre", label: "Nombre", type: "text", required: true, placeholder: "Supervisor de guardia" },
          { key: "telefono", label: "WhatsApp, con código de país", type: "text", placeholder: "+5491122334455", pattern: "\\+[1-9][0-9]{7,14}" },
          { key: "email", label: "Email (respaldo si WhatsApp falla)", type: "text", placeholder: "guardia@empresa.com" },
          { key: "severidad_min", label: "Qué avisos recibe", type: "select", options: SEV, required: true },
          { key: "tipos", label: "Tipos (ninguno marcado = todos)", type: "multi", options: TIPOS },
          { key: "horario_desde", label: "Desde", type: "time", required: true },
          { key: "horario_hasta", label: "Hasta (puede cruzar la medianoche)", type: "time", required: true },
          { key: "activo", label: "Activo", type: "bool" },
        ]}
        columns={[
          { label: "Nombre", render: (r) => <b>{r.nombre}</b> },
          { label: "WhatsApp", num: true, render: (r) => r.telefono ?? <span className="muted">—</span> },
          { label: "Email", render: (r) => r.email ?? <span className="muted">—</span> },
          { label: "Recibe", render: (r) => r.tipos.length ? r.tipos.map((t: string) => TIPO[t]).join(", ") : SEV[r.severidad_min - 1][1] },
          { label: "Horario", num: true, render: (r) => `${r.horario_desde.slice(0, 5)} a ${r.horario_hasta.slice(0, 5)}` },
          { label: "Estado", render: (r) => <Tag text={r.activo ? "Activo" : "Pausado"} tone={r.activo ? "online" : "offline"} /> },
        ]}
        extra={(r) => <Prueba key={r.id} contacto={r} />}
      />
      <Formularios />
      <ClienteFinal />
      <Historial />
    </>
  );
}

function Prueba({ contacto }: { contacto: Row }) {
  const [msg, setMsg] = useState<string | null>(null);
  async function test() {
    const { error } = await supabase.rpc("notify_test" as never, { p_contacto: contacto.id } as never);
    setMsg(errText(error) ?? "En camino. El resultado aparece en el historial en unos segundos.");
    if (!error) setTimeout(() => dispatchEvent(new Event("avisos")), 4000);
  }
  return (
    <div style={{ marginTop: 12 }}>
      <button type="button" className="btn" onClick={test}><Send size={14} /> Enviar mensaje de prueba</button>
      {msg && <p className="hint" role="status">{msg}</p>}
    </div>
  );
}

/** AV-10 — Qué formularios avisan apenas llegan. */
function Formularios() {
  const [rows, setRows] = useState<{ id: string; name: string; notify: boolean }[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const load = () => db.from("form_template").select("id,name,notify").order("name").then(({ data }: { data: typeof rows | null }) => setRows(data ?? []));
  useEffect(() => { load(); }, []);
  async function toggle(id: string, notify: boolean) {
    const { error } = await db.from("form_template").update({ notify }).eq("id", id);
    setErr(errText(error)); load();
  }
  if (!rows.length) return null;
  return (
    <div className="page" style={{ paddingTop: 0 }}>
      <section className="card" aria-labelledby="h-form">
        <h2 id="h-form">Formularios que avisan</h2>
        <p className="hint">Marcá los que tu equipo tiene que ver apenas llegan, como incidentes o fallas.</p>
        {err && <div className="inline-err" role="alert">{err}</div>}
        {rows.map((f) => <label key={f.id} className="chk"><input type="checkbox" checked={f.notify} onChange={(e) => toggle(f.id, e.target.checked)} /> {f.name}</label>)}
      </section>
    </div>
  );
}

/** AV-03 — Avisos a los clientes de la empresa. Apagado hasta que alguien lo prenda. */
function ClienteFinal() {
  const [c, setC] = useState<{ activo: boolean; encuesta: boolean } | null>(null);
  const [err, setErr] = useState<string | null>(null);
  useEffect(() => {
    supabase.from("company").select("settings").limit(1).maybeSingle().then(({ data }) => {
      const a = (data?.settings as { avisos_cliente?: { activo?: boolean; encuesta?: boolean } } | null)?.avisos_cliente;
      setC({ activo: !!a?.activo, encuesta: !!a?.encuesta });
    });
  }, []);
  async function save(n: { activo: boolean; encuesta: boolean }) {
    const { error } = await supabase.rpc("avisos_cliente_set" as never, { p_activo: n.activo, p_encuesta: n.encuesta } as never);
    if (error) setErr(errText(error)); else { setErr(null); setC(n); }
  }
  if (!c) return null;
  return (
    <div className="page" style={{ paddingTop: 0 }}>
      <section className="card" aria-labelledby="h-cli">
        <h2 id="h-cli">Avisos a tus clientes</h2>
        <p className="hint">Llegan al teléfono o email cargado en cada cliente, solo por visitas.</p>
        {err && <div className="inline-err" role="alert">{err}</div>}
        <label className="chk"><input type="checkbox" checked={c.activo} onChange={(e) => save({ activo: e.target.checked, encuesta: e.target.checked && c.encuesta })} /> Avisar cuando el técnico sale (con link y hora de llegada) y cuando llega</label>
        <label className="chk"><input type="checkbox" checked={c.encuesta} disabled={!c.activo} onChange={(e) => save({ ...c, encuesta: e.target.checked })} /> Pedir una calificación de 1 a 5 al terminar</label>
      </section>
    </div>
  );
}

function Historial() {
  const [rows, setRows] = useState<Aviso[] | null>(null);
  const load = () => db.from("notification").select("id,titulo,tipo,nombre,telefono,email,canal,estado,error,error_whatsapp,created_at")
    .order("id", { ascending: false }).limit(100).then(({ data }: { data: Aviso[] | null }) => setRows(data ?? []));
  useEffect(() => { load(); addEventListener("avisos", load); return () => removeEventListener("avisos", load); }, []);
  return (
    <div className="page" style={{ paddingTop: 0 }}>
      <section className="card" aria-labelledby="h-hist">
        <div className="toolbar" style={{ justifyContent: "space-between" }}>
          <h2 id="h-hist">Últimos 100 envíos</h2>
          <button className="btn sm ghost" onClick={load}><RefreshCw size={14} /> Actualizar</button>
        </div>
        {rows?.length ? (
          <div className="tbl-wrap"><table className="tbl">
            <thead><tr><th>Cuándo</th><th>Aviso</th><th>Para</th><th>Resultado</th></tr></thead>
            <tbody>{rows.map((a) => {
              const e = estadoAviso(a);
              const why = [a.error_whatsapp && `WhatsApp: ${a.error_whatsapp}`, a.canal === "email" && a.error && `Email: ${a.error}`].filter(Boolean).join(" · ");
              return (
                <tr key={a.id}>
                  <td className="num">{fmtDateTime(a.created_at)}</td>
                  <td><b>{a.titulo}</b></td>
                  <td>{a.nombre ?? "—"}<div className="hint">{a.canal === "whatsapp" ? a.telefono : a.email}</div></td>
                  <td><Tag text={e.text} tone={e.tone} />{why && <div className="hint">{why}</div>}</td>
                </tr>);
            })}</tbody></table></div>
        ) : <p className="hint">{rows ? "Todavía no se mandó ningún aviso." : "Cargando…"}</p>}
      </section>
    </div>
  );
}
