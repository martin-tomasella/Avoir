import { test, before, after } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import type { AddressInfo } from 'node:net';
import { createServer } from '../src/main.ts';

// Supabase falso: guarda la última request y responde lo que diga `reply`.
let last: { url?: string; headers: http.IncomingHttpHeaders; body: any } | null = null;
let reply: [number, unknown] = [200, {}];
const fake = http.createServer(async (req, res) => {
  let raw = '';
  for await (const c of req) raw += c;
  last = { url: req.url, headers: req.headers, body: JSON.parse(raw) };
  res.writeHead(reply[0], { 'Content-Type': 'application/json' }).end(JSON.stringify(reply[1]));
});

let base = '';
let gw: http.Server;
const listen = (s: http.Server) => new Promise<number>((r) => s.listen(0, '127.0.0.1', () => r((s.address() as AddressInfo).port)));

before(async () => {
  const fp = await listen(fake);
  gw = createServer({ supabaseUrl: `http://127.0.0.1:${fp}`, anonKey: 'anon-test' });
  base = `http://127.0.0.1:${await listen(gw)}`;
});
after(() => { gw.close(); fake.close(); });

const JWT = 'Bearer eyJ.test.jwt';
const post = (path: string, body: unknown, auth: string | null = JWT) =>
  fetch(base + path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(auth ? { Authorization: auth } : {}) },
    body: typeof body === 'string' ? body : JSON.stringify(body),
  });
const INSTALL = 'abcd1234efgh';

test('healthz', async () => {
  const r = await fetch(base + '/healthz');
  assert.equal(r.status, 200);
  assert.equal((await r.json()).ok, true);
});

test('sin JWT → 401 sin llamar a Supabase', async () => {
  last = null;
  const r = await post('/v1/app/ingest', { install: INSTALL, msgs: [] }, null);
  assert.equal(r.status, 401);
  assert.equal(last, null);
});

test('ingest OK reenvía Authorization y apikey y devuelve la respuesta', async () => {
  const rpcRes = { received: 1, pos: 1, evt: 0, rejected: [] };
  reply = [200, rpcRes];
  const msgs = [{ kind: 'position', ts: '2026-12-05T10:00:00Z', lat: -34.6, lon: -58.4 }];
  const r = await post('/v1/app/ingest', { install: INSTALL, msgs });
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), rpcRes);
  assert.equal(last!.url, '/rest/v1/rpc/ingest_app');
  assert.equal(last!.headers.authorization, JWT);
  assert.equal(last!.headers.apikey, 'anon-test');
  assert.deepEqual(last!.body, { p_install: INSTALL, p_msgs: msgs });
});

test('501 msgs → 400', async () => {
  last = null;
  const msgs = Array.from({ length: 501 }, () => ({ kind: 'status', ts: 'x' }));
  const r = await post('/v1/app/ingest', { install: INSTALL, msgs });
  assert.equal(r.status, 400);
  assert.equal(last, null);
});

test('body no JSON → 400', async () => {
  const r = await post('/v1/app/ingest', '{nope');
  assert.equal(r.status, 400);
});

test('Supabase 42501 → 403', async () => {
  reply = [401, { code: '42501', message: 'forbidden' }];
  const r = await post('/v1/app/ingest', { install: INSTALL, msgs: [] });
  assert.equal(r.status, 403);
});

test('Supabase 5xx → 502', async () => {
  reply = [503, { message: 'down' }];
  const r = await post('/v1/app/ingest', { install: INSTALL, msgs: [] });
  assert.equal(r.status, 502);
});

test('Supabase caído (red) → 502', async () => {
  const dead = createServer({ supabaseUrl: 'http://127.0.0.1:1', anonKey: 'x' });
  const p = await listen(dead);
  const r = await fetch(`http://127.0.0.1:${p}/v1/app/ingest`, {
    method: 'POST',
    headers: { Authorization: JWT },
    body: JSON.stringify({ install: INSTALL, msgs: [] }),
  });
  dead.close();
  assert.equal(r.status, 502);
});

test('register OK → {device_id}', async () => {
  reply = [200, '7f1c0000-0000-0000-0000-000000000001'];
  const r = await post('/v1/app/register', { install: INSTALL });
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), { device_id: '7f1c0000-0000-0000-0000-000000000001' });
  assert.equal(last!.url, '/rest/v1/rpc/register_app_device');
  assert.deepEqual(last!.body, { p_install: INSTALL });
});

test('rpc allowlist OK reenvía args, JWT y apikey', async () => {
  reply = [200, [{ id: 't1' }]];
  const r = await post('/v1/app/rpc/app_task_set_status', { p_task: 't1', p_status: 'done' });
  assert.equal(r.status, 200);
  assert.deepEqual(await r.json(), [{ id: 't1' }]);
  assert.equal(last!.url, '/rest/v1/rpc/app_task_set_status');
  assert.equal(last!.headers.authorization, JWT);
  assert.equal(last!.headers.apikey, 'anon-test');
  assert.deepEqual(last!.body, { p_task: 't1', p_status: 'done' });
});

test('rpc fuera de allowlist → 404 sin llamar a Supabase', async () => {
  last = null;
  for (const n of ['ingest_app', 'app_my_tasks2', 'app_my_tasks/x', '..%2Fapp_forms']) {
    const r = await post('/v1/app/rpc/' + n, {});
    assert.equal(r.status, 404, n);
  }
  assert.equal(last, null);
});

test('rpc sin JWT → 401; body no objeto → 400; >256KB → 413', async () => {
  last = null;
  assert.equal((await post('/v1/app/rpc/app_forms', {}, null)).status, 401);
  assert.equal((await post('/v1/app/rpc/app_forms', [1])).status, 400);
  assert.equal((await post('/v1/app/rpc/app_forms', { x: 'a'.repeat(300_000) })).status, 413);
  assert.equal(last, null);
});

test('rpc mapea errores: 22023→400, 42501→403, 5xx→502', async () => {
  reply = [400, { code: '22023', message: 'bad' }];
  assert.equal((await post('/v1/app/rpc/app_submit_form', {})).status, 400);
  reply = [401, { code: '42501', message: 'forbidden' }];
  assert.equal((await post('/v1/app/rpc/app_my_tasks', {})).status, 403);
  reply = [500, { message: 'x' }];
  assert.equal((await post('/v1/app/rpc/app_forms', {})).status, 502);
});

test('healthz con CORS y contadores sin datos personales', async () => {
  const r = await fetch(base + '/healthz');
  assert.equal(r.headers.get('access-control-allow-origin'), '*');
  const h: any = await r.json();
  assert.equal(h.ok, true);
  assert.equal(typeof h.uptime_s, 'number');
  assert.equal(typeof h.version, 'string');
  assert.ok(h.app.requests >= h.app.ok + h.app.errors - 0 && h.app.errors > 0 && h.app.ok > 0);
  assert.equal(typeof h.app.last_ok_at, 'string');
  assert.equal(typeof h.app.last_error, 'string');
  assert.deepEqual(Object.keys(h.tcp).sort(), ['connections', 'listeners']);
  assert.ok(!JSON.stringify(h).includes(INSTALL));
});
