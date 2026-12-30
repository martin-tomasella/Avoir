// Imita a PostgREST en local: misma cantidad de conexiones (10), mismo rol y mismos permisos por fila. Solo para la auditoría.
// El "token" es el id del usuario: NO usar fuera de una base descartable.
import http from 'node:http'; import { createRequire } from 'node:module';
const pg = createRequire(new URL('../../services/gateway/package.json', import.meta.url))('pg');
const pool = new pg.Pool({ connectionString: process.env.PGURL, max: Number(process.env.POOL ?? 10) });
const SQL = { asset_live: 'select * from public.asset_live', device: 'select id,asset_id,kind,identifier,model,os,status,status_at,last_report_at from public.device where active', alarm: "select asset_id,type from public.alarm where status <> 'closed'" };
http.createServer(async (q, r) => {
  let b = ''; for await (const c of q) b += c;
  const db = await pool.connect();
  try {
    const u = q.headers.authorization.slice(7), km = q.url.match(/^\/km\/(.+)$/);
    await db.query('begin');
    await db.query(`select set_config('request.jwt.claims',$1,true)`, [JSON.stringify({ sub: u, role: 'authenticated' })]);
    await db.query(`set local role ${km ? 'service_role' : 'authenticated'}`);
    let x; if (km) x = await db.query("select public.report_km($1, now()-interval '7 days', now()) r", [km[1]]);
    else if (q.url === '/rest/v1/rpc/ingest_app') { const a = JSON.parse(b); x = await db.query('select public.ingest_app($1,$2) r', [a.p_install, JSON.stringify(a.p_msgs)]); }
    else x = await db.query(SQL[q.url.slice(1)]);
    await db.query('commit'); r.writeHead(200, { 'Content-Type': 'application/json' }).end(JSON.stringify(x.rows));
  } catch (e) { await db.query('rollback').catch(() => {}); console.error(e.message); r.writeHead(e.code === '42501' ? 403 : 500, { 'Content-Type': 'application/json' }).end(JSON.stringify({ code: e.code })); }
  finally { db.release(); }
}).listen(8090);
