// Simulador de trackers: manda tramas por TCP/UDP y devuelve lo que responde el colector.
// CLI: node --experimental-strip-types sim/sim.ts <tcp|udp> <host> <port> test/golden/gt06.json
import net from 'node:net';
import dgram from 'node:dgram';
import { pathToFileURL } from 'node:url';
import { readFileSync } from 'node:fs';

// Escribe cada chunk (con una pausa corta entre ellos) y junta la respuesta hasta `waitMs` sin datos o cierre.
export function sendTcp(host: string, port: number, chunks: Buffer[], waitMs = 300): Promise<{ data: Buffer; closed: boolean }> {
  return new Promise((resolve) => {
    const got: Buffer[] = [];
    let closed = false, timer: NodeJS.Timeout;
    const done = () => { clearTimeout(timer); sock.destroy(); resolve({ data: Buffer.concat(got), closed }); };
    const idle = () => { clearTimeout(timer); timer = setTimeout(done, waitMs); };
    const sock = net.connect(port, host, async () => {
      for (const c of chunks) { if (sock.destroyed) break; sock.write(c); await new Promise((r) => setTimeout(r, 20)); }
      idle();
    });
    sock.on('data', (d) => { got.push(d); idle(); });
    sock.on('error', () => {});
    sock.on('close', () => { closed = true; clearTimeout(timer); resolve({ data: Buffer.concat(got), closed }); });
  });
}

export function sendUdp(host: string, port: number, msg: Buffer, waitMs = 300): Promise<Buffer | null> {
  return new Promise((resolve) => {
    const sock = dgram.createSocket(host.includes(':') ? 'udp6' : 'udp4');
    const timer = setTimeout(() => { sock.close(); resolve(null); }, waitMs);
    sock.on('message', (d) => { clearTimeout(timer); sock.close(); resolve(d); });
    sock.send(msg, port, host);
  });
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  const [transport, host, port, file] = process.argv.slice(2);
  if (!transport || !host || !port || !file) { console.error('uso: sim.ts <tcp|udp> <host> <port> <casos.json>'); process.exit(1); }
  const bufs = JSON.parse(readFileSync(file, 'utf8')).map((c: any) => c.input.hex !== undefined ? Buffer.from(c.input.hex, 'hex') : Buffer.from(c.input.ascii, 'latin1'));
  if (transport === 'udp') for (const b of bufs) console.log(b.toString('hex'), '→', (await sendUdp(host, Number(port), b))?.toString('hex') ?? '(sin ack)');
  else { const r = await sendTcp(host, Number(port), bufs, 1000); console.log('acks:', r.data.toString('hex') || '(ninguno)', r.closed ? '(cerrada)' : ''); }
}
