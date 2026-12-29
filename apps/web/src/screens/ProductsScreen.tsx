import { Package } from "lucide-react";
import { canTasks, useMe } from "../lib/me";
import { Crud, money, useRefs } from "../components/Crud";

/** Catálogo con precio y stock (almacén). */
export default function ProductsScreen() {
  const me = useMe();
  const refs = useRefs([]);
  return (
    <Crud
      table="product" title="Productos" sub="Catálogo con precio y stock. Se usan en los pedidos."
      icon={Package} edit={canTasks(me.role)} refs={refs} newLabel="Nuevo producto" order={["name", true]}
      defaults={{ unit: "u", price: 0, stock: 0, active: true }}
      search={(r) => `${r.name} ${r.sku ?? ""}`}
      empty="Cargá el primero con “Nuevo producto”."
      fields={[
        { key: "name", label: "Nombre", type: "text", required: true },
        { key: "sku", label: "Código (SKU)", type: "text" },
        { key: "unit", label: "Unidad", type: "text", required: true, placeholder: "u, kg, m, caja…" },
        { key: "price", label: "Precio", type: "number", required: true },
        { key: "stock", label: "Stock", type: "number", required: true },
        { key: "active", label: "Activo", type: "bool" },
      ]}
      columns={[
        { label: "Producto", render: (r) => <b>{r.name}</b> },
        { label: "Código", render: (r) => r.sku ?? <span className="muted">—</span> },
        { label: "Precio", num: true, r: true, render: (r) => money(r.price) },
        { label: "Stock", num: true, r: true, render: (r) => <span className={Number(r.stock) <= 0 ? "muted" : undefined}>{Number(r.stock).toLocaleString("es-AR")} {r.unit}</span> },
        { label: "Estado", render: (r) => r.active ? "Activo" : <span className="muted">Inactivo</span> },
      ]}
    />
  );
}
