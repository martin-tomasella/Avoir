// Listeners TCP/UDP de trackers. Cada protocolo (collector_api.list_protocols) es una definición del DSL
// (dsl.ts) con su puerto. En prueba solo se loguean tramas; homologado → ingest_device y ACK tras el commit.
import net from 'node:net';
import dgram from 'node:dgram';
import { createFramer, decode, type Msg, type Result } from './dsl.ts';

export type Proto = {
  id: string; name: string; status: 'prueba' | 'homologado'; transport: 'tcp' | 'udp';
  port: number; version_id: string; definition: any;
};
export type Db = {
  list_protocols(): Promise<Proto[]>;
  ingest_device(protocol: string, identifier: string, msgs: Msg[]): Promise<any>;
  log_frames(frames: object[]): Promise<unknown>;
};
type Opts = {
  host?: string; anyPort?: boolean; maxConn?: number; maxPerIp?: number;
  idleMs?: number; imeiMs?: number; maxErrors?: number; flushMs?: number;
};
type Listener = { p: Proto; conns: Set<net.Socket>; close(): void; port(): number };
type Session = { identifier: string | null; known: boolean | null; errors: number };

const log = (o: object) => console.log(JSON.stringify(o));
export const mask = (s: unknown) =>
  typeof s !== 'string' ? '-' : s.length <= 8 ? '****' : `${s.slice(0, 4)}…${s.slice(-4)}`;

export function createCollector(db: Db, o: Opts = {}) {
  const { host = '0.0.0.0', anyPort = false, maxConn = 2000, maxPerIp = 200,
    idleMs = 60_000, imeiMs = 10_000, maxErrors = 5, flushMs = 1000 } = o;
  const listeners = new Map<string, Listener>();
  const perIp = new Map<string, number>();
  let total = 0;

  // Tramas crudas: se acumulan y van en lotes de ≤500 a log_frames.
  let pending: object[] = [];
  async function flush() {
    while (pending.length) {
      const rows = pending.splice(0, 500);
      try { await db.log_frames(rows); }
      catch (e) { log({ tcp: 'log_frames_failed', n: rows.length, err: (e as Error).message }); }
    }
  }
  const flushTimer = setInterval(flush, flushMs);
  flushTimer.unref();
  function logFrame(p: Proto, frame: Buffer, ip: string, identifier: string | null, r: Result) {
    if (pending.length >= 5000) return; // ponytail: con la DB caída se descartan tramas crudas en vez de acumular memoria
    pending.push({
      frame: frame.toString('hex'), received_at: new Date().toISOString(), protocol_id: p.id, port: p.port,
      transport: p.transport, remote_ip: ip, identifier, version_id: p.version_id,
      decoded: r.ok ? { messages: r.messages, ack: r.ack?.toString('hex') ?? null } : null,
      error: r.ok ? null : r.error,
    });
    if (pending.length >= 500) void flush();
  }

  async function onFrame(l: Listener, s: Session, frame: Buffer, ip: string, udp: boolean): Promise<Buffer | null> {
    const p = l.p;
    const r = decode(p.definition, frame, s);
    if (!r.ok) { s.errors++; logFrame(p, frame, ip, s.identifier, r); return null; }
    s.errors = 0;
    if (r.identifier !== s.identifier) { s.identifier = r.identifier; s.known = null; }
    const loginAck = !udp && r.login ? r.ack : null; // UDP: ACK solo con IMEI conocido
    if (p.status !== 'homologado' || !s.identifier || s.known === false) {
      logFrame(p, frame, ip, s.identifier, r);
      return loginAck;
    }
    let res: any;
    try { res = await db.ingest_device(p.id, s.identifier, r.messages); }
    catch (e) { log({ tcp: 'ingest_failed', proto: p.name, imei: mask(s.identifier), err: (e as Error).message }); return null; } // sin ACK: el equipo reintenta
    if (res?.unknown) { s.known = false; logFrame(p, frame, ip, s.identifier, r); return loginAck; }
    s.known = true;
    return udp && r.ack && r.ack.length > frame.length ? null : r.ack;
  }

  function openTcp(l: Listener): Promise<void> {
    const server = net.createServer((sock) => {
      const ip = sock.remoteAddress ?? '-';
      const n = perIp.get(ip) ?? 0;
      if (total >= maxConn || n >= maxPerIp) { sock.destroy(); return; }
      total++; perIp.set(ip, n + 1); l.conns.add(sock);
      const s: Session = { identifier: null, known: null, errors: 0 };
      const framer = createFramer(l.p.definition?.framing);
      let chain = Promise.resolve(), queued = 0;
      sock.setTimeout(idleMs, () => sock.destroy());
      const imeiTimer = setTimeout(() => { if (!s.identifier) sock.destroy(); }, imeiMs);
      sock.on('data', (chunk) => {
        for (const f of framer.push(chunk)) {
          if (++queued > 100) sock.pause(); // tramas en orden, de a una; frena si el equipo manda más rápido que la DB
          chain = chain.then(async () => {
            if (sock.destroyed) return;
            const ack = await onFrame(l, s, f, ip, false);
            if (ack && !sock.destroyed) sock.write(ack);
            if (s.errors >= maxErrors) sock.destroy();
          }).catch((e) => { log({ tcp: 'frame_failed', err: (e as Error).message }); sock.destroy(); })
            .finally(() => { if (--queued === 0) sock.resume(); });
        }
      });
      sock.on('error', () => {});
      sock.on('close', () => {
        clearTimeout(imeiTimer);
        total--; l.conns.delete(sock);
        const k = (perIp.get(ip) ?? 1) - 1;
        if (k) perIp.set(ip, k); else perIp.delete(ip);
        log({ tcp: 'close', proto: l.p.name, ip, imei: mask(s.identifier) });
      });
    });
    l.close = () => { server.close(); for (const c of l.conns) c.destroy(); };
    l.port = () => (server.address() as net.AddressInfo | null)?.port ?? 0;
    return listen(l, server, (cb) => server.listen(anyPort ? 0 : l.p.port, host, cb));
  }

  function openUdp(l: Listener): Promise<void> {
    const sock = dgram.createSocket(host.includes(':') ? 'udp6' : 'udp4');
    sock.on('message', async (msg, rinfo) => {
      // ponytail: sin sesión entre datagramas; el IMEI tiene que venir en cada uno (H02 sí, GT06 por UDP no).
      const s: Session = { identifier: null, known: null, errors: 0 };
      for (const f of createFramer(l.p.definition?.framing).push(msg)) {
        const ack = await onFrame(l, s, f, rinfo.address, true);
        if (ack) sock.send(ack, rinfo.port, rinfo.address);
      }
    });
    l.close = () => { try { sock.close(); } catch {} };
    l.port = () => { try { return sock.address().port; } catch { return 0; } };
    return listen(l, sock, (cb) => sock.bind(anyPort ? 0 : l.p.port, host, cb));
  }

  // Espera a que escuche; si el puerto falla, saca el listener para reintentar en el próximo refresh.
  function listen(l: Listener, emitter: net.Server | dgram.Socket, go: (cb: () => void) => void): Promise<void> {
    return new Promise((resolve) => {
      emitter.once('error', (e) => {
        log({ tcp: 'listen_failed', proto: l.p.name, port: l.p.port, err: e.message });
        if (listeners.get(l.p.id) === l) listeners.delete(l.p.id);
        l.close();
        resolve();
      });
      go(() => { log({ tcp: 'listening', proto: l.p.name, transport: l.p.transport, port: l.port(), status: l.p.status }); resolve(); });
    });
  }

  async function refresh() {
    let list: Proto[];
    try { list = await db.list_protocols(); }
    catch (e) { log({ tcp: 'list_protocols_failed', err: (e as Error).message }); return; }
    const ids = new Set(list.map((p) => p.id));
    for (const [id, l] of listeners) if (!ids.has(id)) { l.close(); listeners.delete(id); }
    const opening: Promise<void>[] = [];
    for (const p of list) {
      const cur = listeners.get(p.id);
      if (cur && cur.p.port === p.port && cur.p.transport === p.transport) { cur.p = p; continue; } // definición/estado en caliente
      cur?.close();
      const l: Listener = { p, conns: new Set(), close: () => {}, port: () => 0 };
      listeners.set(p.id, l);
      opening.push(p.transport === 'udp' ? openUdp(l) : openTcp(l));
    }
    await Promise.all(opening);
  }

  return {
    refresh,
    stats: () => ({ listeners: listeners.size, connections: total }),
    address: (id: string) => listeners.get(id)?.port() ?? 0,
    async close() {
      clearInterval(flushTimer);
      for (const l of listeners.values()) l.close();
      listeners.clear();
      await flush();
    },
  };
}
