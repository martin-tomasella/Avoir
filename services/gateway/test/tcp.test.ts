// Integración: sockets reales en 127.0.0.1 (puerto 0) y DB falsa inyectada.
import { test, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import net from 'node:net';
import { createCollector, type Db, type Proto } from '../src/tcp.ts';
import { sendTcp, sendUdp } from '../sim/sim.ts';
import { loadDef } from './golden/load.ts';

const H = '127.0.0.1';
const IMEI = '359000000000001';
const LOGIN = Buffer.from('78780d0103590000000000010001ab7c0d0a', 'hex');
const LOGIN_ACK = '787805010001d9dc0d0a';
const LOC = Buffer.from('78781f121a0c050c2313c903b651400643746028185a02d207123400abcd000211740d0a', 'hex');
const HB = Buffer.from('78780a1346060400020003a97d0d0a', 'hex');
const HB_ACK = '787805130003cae30d0a';
const H02_V1 = Buffer.from('*HQ,865205030000001,V1,123519,A,3436.0000,S,05822.8000,W,010.00,090,051226,FFFFFBFF,722,07,0,0,6#');
const H02_XT = Buffer.from('*HQ,865205030000001,XT,V,0,0#');

const proto = (name: string, status: Proto['status'], transport: Proto['transport'] = 'tcp'): Proto =>
  ({ id: `id-${name}`, name, status, transport, port: 5000, version_id: `v-${name}`, definition: loadDef(name) });

function fakeDb(protos: Proto[], known = new Set([IMEI, '865205030000001'])) {
  const calls = { ingest: [] as any[], logs: [] as any[][] };
  const db: Db & { protos: Proto[]; calls: typeof calls; hold?: Promise<void> } = {
    protos, calls,
    async list_protocols() { return db.protos; },
    async ingest_device(protocol, identifier, msgs) {
      await db.hold;
      calls.ingest.push({ protocol, identifier, msgs });
      return known.has(identifier) ? { received: msgs.length, pos: msgs.length, evt: 0, rejected: 0 } : { unknown: true };
    },
    async log_frames(frames) { assert.ok(frames.length <= 500); calls.logs.push(frames); return frames.length; },
  };
  return db;
}

let col: ReturnType<typeof createCollector> | null = null;
afterEach(async () => { await col?.close(); col = null; });
async function start(db: Db, opts = {}) {
  col = createCollector(db, { host: H, anyPort: true, flushMs: 50, ...opts });
  await col.refresh();
  return col;
}
const logged = (db: ReturnType<typeof fakeDb>) => db.calls.logs.flat();

test('GT06 homologado: login, posición y heartbeat (partidos y pegados) → ingest y ACKs', async () => {
  const db = fakeDb([proto('gt06', 'homologado')]);
  const c = await start(db);
  const all = Buffer.concat([LOGIN, LOC, HB]);
  const r = await sendTcp(H, c.address('id-gt06'), [all.subarray(0, 7), all.subarray(7, 30), all.subarray(30)]);
  assert.equal(r.data.toString('hex'), LOGIN_ACK + HB_ACK);
  assert.deepEqual(db.calls.ingest.map((x) => [x.protocol, x.identifier, x.msgs.length]), [['id-gt06', IMEI, 0], ['id-gt06', IMEI, 1], ['id-gt06', IMEI, 0]]);
  assert.equal(db.calls.ingest[1].msgs[0].lat, -34.6);
  assert.deepEqual(logged(db), []);
});

test('ACK solo después del commit de ingest_device', async () => {
  const db = fakeDb([proto('gt06', 'homologado')]);
  const c = await start(db);
  let release!: () => void;
  db.hold = new Promise((r) => (release = r));
  const sock = net.connect(c.address('id-gt06'), H);
  const got: Buffer[] = [];
  sock.on('data', (d) => got.push(d));
  sock.write(LOGIN);
  await new Promise((r) => setTimeout(r, 150));
  assert.equal(got.length, 0, 'ACK antes del commit');
  release();
  await new Promise((r) => setTimeout(r, 100));
  assert.equal(Buffer.concat(got).toString('hex'), LOGIN_ACK);
  sock.destroy();
});

test('IMEI desconocido: ACK de login + log_frames, sin más ingest ni ACKs', async () => {
  const db = fakeDb([proto('gt06', 'homologado')], new Set());
  const c = await start(db);
  const r = await sendTcp(H, c.address('id-gt06'), [LOGIN, LOC, HB]);
  assert.equal(r.data.toString('hex'), LOGIN_ACK);
  assert.equal(db.calls.ingest.length, 1); // sólo la consulta del login (devuelve unknown, no ingiere)
  await new Promise((r) => setTimeout(r, 100));
  const rows = logged(db);
  assert.equal(rows.length, 3);
  assert.deepEqual(rows.map((x) => [x.identifier, x.protocol_id, x.error]), [[IMEI, 'id-gt06', null], [IMEI, 'id-gt06', null], [IMEI, 'id-gt06', null]]);
  assert.equal(rows[0].frame, LOGIN.toString('hex'));
});

test('protocolo en prueba: solo log_frames (lotes ≤500), nunca ingest', async () => {
  const db = fakeDb([proto('gt06', 'prueba')]);
  const c = await start(db);
  const r = await sendTcp(H, c.address('id-gt06'), [LOGIN, Buffer.concat(Array(599).fill(HB))], 500);
  assert.equal(r.data.toString('hex'), LOGIN_ACK); // supuesto: el login se responde para que el equipo siga mandando
  assert.equal(db.calls.ingest.length, 0);
  await new Promise((r) => setTimeout(r, 100));
  assert.equal(logged(db).length, 600);
  assert.ok(db.calls.logs.every((b) => b.length <= 500));
});

test('5 errores seguidos cierran la conexión', async () => {
  const db = fakeDb([proto('gt06', 'homologado')]);
  const c = await start(db);
  const bad = Buffer.from(LOGIN); bad[bad.length - 3] ^= 1; // CRC inválido
  const r = await sendTcp(H, c.address('id-gt06'), [LOGIN, Buffer.concat(Array(5).fill(bad))], 1000);
  assert.ok(r.closed);
  await new Promise((r) => setTimeout(r, 100));
  assert.equal(logged(db).filter((x) => x.error === 'checksum').length, 5);
});

test('sin IMEI en el plazo → cierra', async () => {
  const c = await start(fakeDb([proto('gt06', 'homologado')]), { imeiMs: 100 });
  const r = await sendTcp(H, c.address('id-gt06'), [HB], 1000);
  assert.ok(r.closed);
});

test('límite de conexiones por IP y contadores', async () => {
  const c = await start(fakeDb([proto('gt06', 'homologado')]), { maxPerIp: 2 });
  const port = c.address('id-gt06');
  const socks = [net.connect(port, H), net.connect(port, H)];
  await new Promise((r) => setTimeout(r, 100));
  assert.deepEqual(c.stats(), { listeners: 1, connections: 2 });
  const third = await sendTcp(H, port, [LOGIN], 500);
  assert.ok(third.closed);
  assert.equal(third.data.length, 0);
  socks.forEach((s) => s.destroy());
});

test('UDP H02: ingiere, ACK solo con IMEI conocido y nunca más grande que la entrada', async () => {
  const p = proto('h02', 'homologado', 'udp');
  const xtDef = structuredClone(p.definition);
  xtDef.messages[1].ack.ascii = ['*HQ,', { field: '_imei' }, ',V4#'];
  p.definition = xtDef;
  const db = fakeDb([p]);
  const c = await start(db);
  const port = c.address('id-h02');
  assert.equal(await sendUdp(H, port, H02_V1), null); // V1 no tiene ACK
  assert.equal(db.calls.ingest[0].msgs[0].speed, 18.52);
  assert.equal((await sendUdp(H, port, H02_XT))?.toString(), '*HQ,865205030000001,V4#');

  xtDef.messages[1].ack.ascii = ['*HQ,', { field: '_imei' }, ',V4,XT,MUY-LARGO#'];
  assert.equal(await sendUdp(H, port, H02_XT), null, 'ACK más grande que la entrada');

  xtDef.messages[1].ack.ascii = ['*HQ,', { field: '_imei' }, ',V4#'];
  assert.equal(await sendUdp(H, port, Buffer.from(String(H02_XT).replace('865205030000001', '111111111111111'))), null, 'IMEI desconocido');
});

test('registro: refresh actualiza definición/estado y cierra protocolos que ya no están', async () => {
  const db = fakeDb([proto('gt06', 'prueba')]);
  const c = await start(db);
  const port = c.address('id-gt06');
  db.protos = [proto('gt06', 'homologado')];
  await c.refresh();
  assert.equal(c.address('id-gt06'), port, 'no reabre el listener');
  await sendTcp(H, port, [LOGIN]);
  assert.equal(db.calls.ingest.length, 1);
  db.protos = [];
  await c.refresh();
  await new Promise((r) => setTimeout(r, 50));
  assert.deepEqual(c.stats(), { listeners: 0, connections: 0 });
  const r = await sendTcp(H, port, [LOGIN], 200);
  assert.ok(r.closed && r.data.length === 0);
});

test('list_protocols falla: conserva listeners', async () => {
  const db = fakeDb([proto('gt06', 'homologado')]);
  const c = await start(db);
  db.list_protocols = async () => { throw new Error('db down'); };
  await c.refresh();
  assert.equal(c.stats().listeners, 1);
});
