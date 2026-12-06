import { useEffect, useState } from "react";
import { ShoppingCart, Trash2, Plus } from "lucide-react";
import { canTasks, errText, useMe } from "../lib/me";
import { Crud, Tag, db, fmtDateTime, money, useRefs, type Row } from "../components/Crud";

const STATUS: [string, string][] = [["draft", "Borrador"], ["confirmed", "Confirmado"], ["delivered", "Entregado"], ["cancelled", "Cancelado"]];
const LABEL = Object.fromEntries(STATUS);
const TONE = { draft: "offline", confirmed: "recent", delivered: "online", cancelled: "alarm" } as const;

/** Pedidos de clientes con sus ítems (productos, cantidad, precio). */
export default function OrdersScreen() {
  const me = useMe();
  const edit = canTasks(me.role);
  const refs = useRefs(["client", "asset"]);
  const [totals, setTotals] = useState<Map<string, number>>(new Map());

  async function loadTotals() {
    const { data } = await db.from("sales_order_item").select("order_id,qty,price").limit(10000);
    const m = new Map<string, number>();
    for (const i of (data ?? []) as Row[]) m.set(i.order_id, (m.get(i.order_id) ?? 0) + Number(i.qty) * Number(i.price));
    setTotals(m);
  }
  useEffect(() => { loadTotals(); }, []);

  return (
    <Crud
      table="sales_order" title="Pedidos" sub="Pedidos de clientes. Guardá el pedido y después cargá sus productos."
      icon={ShoppingCart} edit={edit} refs={refs} newLabel="Nuevo pedido" order={["created_at", false]} defaults={{ status: "draft" }}
      search={(r, rf) => `${rf.client.get(r.client_id) ?? ""} ${LABEL[r.status]} ${r.notes ?? ""}`}
      empty="Cargá el primero con “Nuevo pedido”."
      fields={[
        { key: "client_id", label: "Cliente", type: "ref", ref: "client", required: true },
        { key: "asset_id", label: "Tomado por", type: "ref", ref: "asset" },
        { key: "status", label: "Estado", type: "select", options: STATUS, required: true },
        { key: "notes", label: "Notas", type: "textarea" },
      ]}
      columns={[
        { label: "Fecha", num: true, render: (r) => fmtDateTime(r.created_at) },
        { label: "Cliente", render: (r, rf) => <b>{rf.client.get(r.client_id) ?? "—"}</b> },
        { label: "Tomado por", render: (r, rf) => rf.asset.get(r.asset_id) ?? <span className="muted">—</span> },
        { label: "Total", num: true, r: true, render: (r) => money(totals.get(r.id) ?? 0) },
        { label: "Estado", render: (r) => <Tag text={LABEL[r.status] ?? r.status} tone={TONE[r.status as keyof typeof TONE] ?? "offline"} /> },
      ]}
      extra={(order) => <Items order={order} edit={edit} onChange={loadTotals} />}
    />
  );
}

function Items({ order, edit, onChange }: { order: Row; edit: boolean; onChange: () => void }) {
  const me = useMe();
  const [items, setItems] = useState<Row[]>([]);
  const [products, setProducts] = useState<Row[]>([]);
  const [add, setAdd] = useState({ product_id: "", qty: "1" });
  const [err, setErr] = useState<string | null>(null);

  async function load() {
    const { data } = await db.from("sales_order_item").select("id,product_id,qty,price").eq("order_id", order.id);
    setItems(data ?? []);
  }
  useEffect(() => {
    load();
    db.from("product").select("id,name,price,unit").eq("active", true).order("name").then(({ data }: { data: Row[] | null }) => setProducts(data ?? []));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [order.id]);

  const name = (id: string) => products.find((p) => p.id === id)?.name ?? "Producto";
  const total = items.reduce((s, i) => s + Number(i.qty) * Number(i.price), 0);

  async function addItem(e: React.FormEvent) {
    e.preventDefault();
    const p = products.find((x) => x.id === add.product_id);
    const qty = Number(add.qty);
    if (!p || !(qty > 0)) return setErr("Elegí un producto y una cantidad mayor a 0.");
    const { error } = await db.from("sales_order_item").insert({ company_id: me.company_id, order_id: order.id, product_id: p.id, qty, price: p.price });
    if (error) return setErr(errText(error));
    setErr(null);
    setAdd({ product_id: "", qty: "1" });
    await load();
    onChange();
  }

  async function del(id: string) {
    const { error } = await db.from("sales_order_item").delete().eq("id", id);
    if (error) return setErr(errText(error));
    await load();
    onChange();
  }

  return (
    <div className="form" style={{ borderTop: "1px solid var(--line)", paddingTop: 12 }}>
      <h3 style={{ fontSize: "var(--t-md)" }}>Productos del pedido</h3>
      {!items.length ? <p className="hint">Todavía no tiene productos.</p> : (
        <table className="tbl">
          <tbody>
            {items.map((i) => (
              <tr key={i.id}>
                <td>{name(i.product_id)}</td>
                <td className="num r">{Number(i.qty).toLocaleString("es-AR")} × {money(i.price)}</td>
                <td className="num r">{money(Number(i.qty) * Number(i.price))}</td>
                {edit && <td className="r"><button className="icon-btn" onClick={() => del(i.id)} aria-label="Quitar producto"><Trash2 size={14} /></button></td>}
              </tr>
            ))}
            <tr><td><b>Total</b></td><td /><td className="num r"><b>{money(total)}</b></td>{edit && <td />}</tr>
          </tbody>
        </table>
      )}
      {edit && (
        <form onSubmit={addItem} style={{ display: "flex", gap: 8, alignItems: "end", flexWrap: "wrap" }}>
          <label className="field" style={{ flex: "1 1 160px" }}><span>Producto</span>
            <select value={add.product_id} onChange={(e) => setAdd({ ...add, product_id: e.target.value })}>
              <option value="">Elegir…</option>
              {products.map((p) => <option key={p.id} value={p.id}>{p.name} · {money(p.price)}</option>)}
            </select>
          </label>
          <label className="field" style={{ width: 90 }}><span>Cantidad</span>
            <input type="number" min="0" step="any" value={add.qty} onChange={(e) => setAdd({ ...add, qty: e.target.value })} />
          </label>
          <button className="btn"><Plus size={14} /> Agregar</button>
        </form>
      )}
      {!products.length && edit && <p className="hint">Primero cargá productos en Productos.</p>}
      {err && <div className="inline-err" role="alert">{err}</div>}
    </div>
  );
}
