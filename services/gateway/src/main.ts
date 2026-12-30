// Colector Avoir. Hoy: entrada HTTP de la app móvil → RPCs de Supabase.
// Listeners TCP/UDP de trackers: src/tcp.ts (se activan con COLLECTOR_DB_URL).
import http from 'node:http';
import { pathToFileURL } from 'node:url';
import { createCollector, mask } from './tcp.ts';
import { pgDb } from './db.ts';

type Config = {
  supabaseUrl: string; anonKey: string; trustProxy?: boolean;
  tcpStats?: () => { listeners: number; connections: number };
};

const MAX_BODY = 256 * 1024;
const APP_RPCS = new Set(['app_my_tasks', 'app_task_set_status', 'app_forms', 'app_submit_form']);
const STARTED = Date.now();
// Contadores para /healthz (la web muestra el estado del colector). Sin datos personales.
const app = { requests: 0, ok: 0, errors: 0, last_ok_at: null as string | null, last_error_at: null as string | null, last_error: null as string | null };
const MAX_MSGS = 500;
const LIMIT_IP = 600; // req/min; alto porque la red celular comparte una IP entre muchos teléfonos. Cada uno tiene su propio tope abajo
const LIMIT_INSTALL = 60; // req/min

// ponytail: ventana fija en memoria, por proceso. Con >1 réplica cada una cuenta aparte
// y se pierde al reiniciar; pasar a Redis/rate limit del proxy si se escala horizontalmente.
const hits = new Map<string, number>();
setInterval(() => hits.clear(), 60_000).unref();
function limited(key: string, max: number): boolean {
  const n = (hits.get(key) ?? 0) + 1;
  hits.set(key, n);
  return n > max;
}


class HttpError extends Error {
  status: number;
  constructor(status: number, msg: string) { super(msg); this.status = status; }
}

async function readJson(req: http.IncomingMessage): Promise<any> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const c of req) {
    size += c.length;
    if (size > MAX_BODY) throw new HttpError(413, 'body_too_large');
    chunks.push(c);
  }
  try { return JSON.parse(Buffer.concat(chunks).toString('utf8')); }
  catch { throw new HttpError(400, 'invalid_json'); }
}

async function rpc(cfg: Config, fn: string, auth: string, args: unknown): Promise<[number, unknown]> {
  let res: Response;
  try {
    res = await fetch(`${cfg.supabaseUrl}/rest/v1/rpc/${fn}`, {
      method: 'POST',
      headers: { apikey: cfg.anonKey, Authorization: auth, 'Content-Type': 'application/json' },
      body: JSON.stringify(args),
      signal: AbortSignal.timeout(10_000),
    });
  } catch {
    return [502, { error: 'upstream_unavailable' }];
  }
  const body = await res.json().catch(() => null);
  if (res.ok) return [200, body];
  if (res.status >= 500) return [502, { error: 'upstream_error' }];
  const code = body?.code;
  return [code === '42501' ? 403 : code === '22023' ? 400 : res.status, body ?? { error: 'upstream_rejected' }];
}

export function createServer(cfg: Config): http.Server {
  return http.createServer(async (req, res) => {
    const t0 = performance.now();
    const ip = (cfg.trustProxy && String(req.headers['x-forwarded-for'] ?? '').split(',').pop()?.trim())
      || req.socket.remoteAddress || '-';
    let install: unknown;
    let status = 500;
    let out: unknown = { error: 'internal' };
    try {
      [status, out] = await handle();
    } catch (e) {
      if (e instanceof HttpError) [status, out] = [e.status, { error: e.message }];
      else console.error('unhandled', (e as Error)?.message);
    }
    if (req.url?.startsWith('/v1/app/')) {
      const now = new Date().toISOString();
      app.requests++;
      if (status < 400) { app.ok++; app.last_ok_at = now; }
      else { app.errors++; app.last_error_at = now; app.last_error = `${status} ${(out as any)?.code ?? (out as any)?.error ?? ''}`.trim(); }
    }
    const cors = req.url === '/healthz' ? { 'Access-Control-Allow-Origin': '*' } : {};
    res.writeHead(status, { 'Content-Type': 'application/json', ...cors }).end(JSON.stringify(out));
    // Una línea por request. Nunca JWT ni body.
    console.log(JSON.stringify({ m: req.method, p: req.url, s: status, ms: Math.round(performance.now() - t0), ip, install: mask(install) }));

    async function handle(): Promise<[number, unknown]> {
      if (req.method === 'GET' && req.url === '/healthz') {
        return [200, { ok: true, uptime_s: Math.round((Date.now() - STARTED) / 1000), version: process.env.APP_VERSION ?? 'dev',
          app, tcp: cfg.tcpStats?.() ?? { listeners: 0, connections: 0 } }];
      }
      const rpcName = req.url?.startsWith('/v1/app/rpc/') ? req.url.slice('/v1/app/rpc/'.length) : null;
      const route = req.method === 'POST' && (req.url === '/v1/app/register' ? 'register' : req.url === '/v1/app/ingest' ? 'ingest'
        : rpcName !== null && APP_RPCS.has(rpcName) ? 'rpc' : null);
      if (!route) return [404, { error: 'not_found' }];
      if (limited(`ip:${ip}`, LIMIT_IP)) return [429, { error: 'rate_limited' }];
      const auth = req.headers.authorization;
      if (!auth || !/^Bearer \S+$/.test(auth)) return [401, { error: 'missing_jwt' }];

      const body = await readJson(req);
      if (route === 'rpc') {
        if (!body || typeof body !== 'object' || Array.isArray(body)) return [400, { error: 'bad_args' }];
        return rpc(cfg, rpcName!, auth, body);
      }
      install = body?.install;
      if (typeof install !== 'string' || install.length < 8 || install.length > 64) return [400, { error: 'bad_install' }];
      if (limited(`install:${install}`, LIMIT_INSTALL)) return [429, { error: 'rate_limited' }];

      if (route === 'register') {
        const [s, r] = await rpc(cfg, 'register_app_device', auth, { p_install: install });
        return s === 200 ? [200, { device_id: r }] : [s, r];
      }
      if (!Array.isArray(body.msgs) || body.msgs.length > MAX_MSGS) return [400, { error: 'bad_msgs' }];
      return rpc(cfg, 'ingest_app', auth, { p_install: install, p_msgs: body.msgs });
    }
  });
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const { SUPABASE_URL, SUPABASE_ANON_KEY, PORT = '8080', TRUST_PROXY } = process.env;
  if (!SUPABASE_URL || !SUPABASE_ANON_KEY) {
    console.error('Faltan SUPABASE_URL / SUPABASE_ANON_KEY');
    process.exit(1);
  }
  // Listeners TCP/UDP de trackers: solo con COLLECTOR_DB_URL (rol collector); sin ella sigue la entrada HTTP.
  let tcp: ReturnType<typeof createCollector> | null = null;
  if (process.env.COLLECTOR_DB_URL) {
    tcp = createCollector(pgDb(process.env.COLLECTOR_DB_URL));
    await tcp.refresh();
    setInterval(tcp.refresh, 30_000).unref();
  } else console.log('COLLECTOR_DB_URL no definida: listeners TCP/UDP apagados');
  const server = createServer({ supabaseUrl: SUPABASE_URL.replace(/\/$/, ''), anonKey: SUPABASE_ANON_KEY, trustProxy: TRUST_PROXY === '1', tcpStats: tcp?.stats });
  server.listen(Number(PORT), () => console.log(`gateway escuchando en :${PORT}`));
  process.on('SIGTERM', () => server.close(async () => { await tcp?.close(); process.exit(0); }));
}
