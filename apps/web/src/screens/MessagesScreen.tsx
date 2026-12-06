// Mensajes: conversación con cada persona en campo (la app lee y responde) y avisos a todos.
import { useEffect, useMemo, useRef, useState } from "react";
import { MessageSquare, Megaphone, Send } from "lucide-react";
import { supabase } from "../lib/supabase";
import { errText, useMe } from "../lib/me";
import { Empty } from "../components/ui";
import { db, fmtDateTime, useRefs, type Row } from "../components/Crud";

const ALL = "__all"; // avisos a todos (asset_id null)

export default function MessagesScreen() {
  const me = useMe();
  const refs = useRefs(["asset"]);
  const [msgs, setMsgs] = useState<Row[]>([]);
  const [sel, setSel] = useState<string>(ALL);
  const [text, setText] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const end = useRef<HTMLDivElement>(null);

  async function load() {
    const { data, error } = await db.from("message").select("*").order("created_at", { ascending: true }).limit(5000);
    setErr(errText(error));
    setMsgs(data ?? []);
  }

  useEffect(() => {
    load();
    const ch = supabase.channel("messages")
      .on("postgres_changes", { event: "*", schema: "public", table: "message" }, () => load())
      .subscribe();
    return () => { supabase.removeChannel(ch); };
  }, []);

  const thread = useMemo(() => msgs.filter((m) => (sel === ALL ? m.asset_id == null : m.asset_id === sel)), [msgs, sel]);
  const unread = (a: string) => msgs.filter((m) => m.asset_id === a && m.from_user == null && !m.read_at).length;
  const last = (a: string) => msgs.filter((m) => m.asset_id === a).slice(-1)[0] as Row | undefined;
  const people = [...refs.asset.entries()].sort((x, y) =>
    (last(y[0])?.created_at ?? "").localeCompare(last(x[0])?.created_at ?? "") || x[1].localeCompare(y[1]));

  useEffect(() => {
    end.current?.scrollIntoView({ block: "end" });
    const ids = thread.filter((m) => m.from_user == null && !m.read_at).map((m) => m.id);
    if (ids.length) db.from("message").update({ read_at: new Date().toISOString() }).in("id", ids).then(() => {});
  }, [thread]);

  async function send(e: React.FormEvent) {
    e.preventDefault();
    const body = text.trim();
    if (!body) return;
    const { error } = await db.from("message").insert({ company_id: me.company_id, asset_id: sel === ALL ? null : sel, body });
    if (error) return setErr(errText(error));
    setText("");
  }

  return (
    <div className="page">
      <header className="ph"><div><h1>Mensajes</h1><p className="sub">Conversaciones con el personal en campo y avisos para todos. Llegan a la app.</p></div></header>
      {err && <div className="inline-err" role="alert">{err}</div>}
      <div style={{ display: "grid", gridTemplateColumns: "minmax(220px, 300px) 1fr", gap: 16, minHeight: 480 }}>
        <section className="card" style={{ overflow: "auto", maxHeight: "70vh" }}>
          <ul className="mw-list">
            <li>
              <button className={"mw-row" + (sel === ALL ? " on" : "")} onClick={() => setSel(ALL)}>
                <b><Megaphone size={14} aria-hidden="true" /> Avisos a todos</b>
                <small>Lo ven todas las personas en la app</small>
              </button>
            </li>
            {people.map(([id, name]) => {
              const n = unread(id), l = last(id);
              return (
                <li key={id}>
                  <button className={"mw-row" + (sel === id ? " on" : "")} onClick={() => setSel(id)}>
                    <b>{name}</b>
                    {n > 0 && <span className="tag t-alarm">{n}</span>}
                    <small>{l ? l.body.slice(0, 60) : "Sin mensajes"}</small>
                  </button>
                </li>
              );
            })}
          </ul>
        </section>
        <section className="card" style={{ display: "flex", flexDirection: "column", maxHeight: "70vh" }}>
          <header style={{ padding: "12px 16px", borderBottom: "1px solid var(--line)" }}>
            <h2>{sel === ALL ? "Avisos a todos" : refs.asset.get(sel) ?? "Conversación"}</h2>
          </header>
          <div style={{ flex: 1, overflow: "auto", padding: 16, display: "flex", flexDirection: "column", gap: 8 }}>
            {!thread.length && <Empty icon={MessageSquare} title="Sin mensajes">{sel === ALL ? "Escribí un aviso para todo el personal." : "Escribí el primer mensaje."}</Empty>}
            {thread.map((m) => {
              const fromField = m.from_user == null;
              return (
                <div key={m.id} style={{
                  alignSelf: fromField ? "flex-start" : "flex-end", maxWidth: "75%", padding: "8px 12px", borderRadius: 12,
                  background: fromField ? "var(--surface-2)" : "var(--accent-soft)", border: "1px solid var(--line)",
                }}>
                  <div style={{ whiteSpace: "pre-wrap" }}>{m.body}</div>
                  <small className="muted">{fmtDateTime(m.created_at)}{!fromField && m.asset_id ? (m.read_at ? " · leído" : " · enviado") : ""}</small>
                </div>
              );
            })}
            <div ref={end} />
          </div>
          <form onSubmit={send} style={{ display: "flex", gap: 8, padding: 12, borderTop: "1px solid var(--line)" }}>
            <input value={text} onChange={(e) => setText(e.target.value)} maxLength={2000} placeholder={sel === ALL ? "Aviso para todos…" : "Escribí un mensaje…"} style={{ flex: 1 }} aria-label="Mensaje" />
            <button className="btn primary" disabled={!text.trim()}><Send size={15} /> Enviar</button>
          </form>
        </section>
      </div>
    </div>
  );
}
