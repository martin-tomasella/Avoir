// Carga de la auditoría (reemplaza a k6: sin instalar nada). Uso: node carga.mjs <multiplicador> <segundos>
// COLECTOR y REST por entorno. Modelo abierto: los pedidos salen a su ritmo aunque el servidor se atrase.
import crypto from 'node:crypto';
const X = Number(process.argv[2] ?? 1), SECS = Number(process.argv[3] ?? 60);
const COL = process.env.COLECTOR ?? 'http://127.0.0.1:8080', REST = process.env.REST ?? 'http://127.0.0.1:8090';
const id = (s) => crypto.createHash('md5').update(s).digest('hex').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');
const rnd = (n) => 1 + Math.floor(Math.random() * n);
const m = {}; let vivos = 0;
async function pedir(k, url, init) {
  const r = (m[k] ??= { ms: [], err: {} }), t = performance.now(); vivos++;
  try { const x = await fetch(url, { ...init, signal: AbortSignal.timeout(15_000) }); await x.arrayBuffer(); if (!x.ok) r.err[x.status] = (r.err[x.status] ?? 0) + 1; }
  catch { r.err.red = (r.err.red ?? 0) + 1; }
  r.ms.push(performance.now() - t); vivos--;
}
const H = (u) => ({ Authorization: `Bearer ${id(u)}`, 'Content-Type': 'application/json' });
let seq = 0;
const flujos = [
  [1000 / 104, () => { const c = rnd(100), n = rnd(10); return pedir('envio_posicion', `${COL}/v1/app/ingest`, { method: 'POST', headers: { ...H(`audit_u${c}_${n}`), 'X-Forwarded-For': `10.${c}.${n}.${rnd(250)}` },
      body: JSON.stringify({ install: `audit-install-${c}-${n}`, msgs: [{ kind: 'position', ts: new Date(Date.now() - (seq++ % 1000)).toISOString(), lat: -34.6 + Math.random() / 50, lon: -58.4 + Math.random() / 50, speed: 20 }, { kind: 'status', ts: new Date().toISOString(), battery: 80 }] }) }); }],
  [100 / 20, () => { const h = { headers: H(`audit_u${rnd(100)}_0`) }; return Promise.all(['asset_live', 'device', 'alarm'].map((t) => pedir(`panel_${t}`, `${REST}/${t}`, h))); }],
  [100 / 3600, () => pedir('reporte_km', `${REST}/km/${id(`audit_c${rnd(100)}`)}`, { headers: H('audit_u1_0') })],
];
const fin = Date.now() + SECS * 1000;
const lanzar = ([porSeg, f]) => { const sig = () => { if (Date.now() >= fin) return; f(); setTimeout(sig, -Math.log(1 - Math.random()) * 1000 / (porSeg * X)); }; sig(); };
flujos.forEach(lanzar);
await new Promise((r) => setTimeout(r, SECS * 1000));
while (vivos > 0) await new Promise((r) => setTimeout(r, 100));
const p = (a, q) => Math.round(a[Math.min(a.length - 1, Math.floor(a.length * q))]);
const out = { x: X, segundos: SECS, flujos: {} }; let tot = 0, err = 0;
for (const [k, { ms, err: e }] of Object.entries(m)) { ms.sort((a, b) => a - b); const n = Object.values(e).reduce((a, b) => a + b, 0); tot += ms.length; err += n;
  out.flujos[k] = { pedidos: ms.length, rps: +(ms.length / SECS).toFixed(1), p50: p(ms, .5), p95: p(ms, .95), p99: p(ms, .99), max: p(ms, 1), errores: e }; }
out.error_pct = +(100 * err / tot).toFixed(2); console.log(JSON.stringify(out)); process.exit();
