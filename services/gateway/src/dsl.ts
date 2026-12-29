// Intérprete del DSL declarativo de protocolos de trackers (formato en README, ejemplos en test/golden/defs).
// Vocabulario cerrado, sin eval ni regex. decode() nunca lanza: devuelve un Result.
export const MAX_FRAME = 4096;
const MAX_OPS = 2000; // campos + operaciones por trama

export type Msg = Record<string, unknown>;
export type Result =
  | { ok: true; messages: Msg[]; ack: Buffer | null; identifier: string | null; login: boolean }
  | { ok: false; error: string };

class DslError extends Error {}
const fail = (m: string): never => { throw new DslError(m); };

export function crc16x25(b: Buffer): number {
  let crc = 0xffff;
  for (const x of b) {
    crc ^= x;
    for (let i = 0; i < 8; i++) crc = crc & 1 ? (crc >>> 1) ^ 0x8408 : crc >>> 1;
  }
  return ~crc & 0xffff;
}

type NumT = 'u1' | 's1' | 'u2be' | 'u2le' | 's2be' | 's2le' | 'u4be' | 'u4le' | 's4be' | 's4le';
const NUM: Record<NumT, [number, (b: Buffer, i: number) => number, (b: Buffer, v: number) => unknown]> = {
  u1: [1, (b, i) => b.readUInt8(i), (b, v) => b.writeUInt8(v)],
  s1: [1, (b, i) => b.readInt8(i), (b, v) => b.writeInt8(v)],
  u2be: [2, (b, i) => b.readUInt16BE(i), (b, v) => b.writeUInt16BE(v)],
  u2le: [2, (b, i) => b.readUInt16LE(i), (b, v) => b.writeUInt16LE(v)],
  s2be: [2, (b, i) => b.readInt16BE(i), (b, v) => b.writeInt16BE(v)],
  s2le: [2, (b, i) => b.readInt16LE(i), (b, v) => b.writeInt16LE(v)],
  u4be: [4, (b, i) => b.readUInt32BE(i), (b, v) => b.writeUInt32BE(v)],
  u4le: [4, (b, i) => b.readUInt32LE(i), (b, v) => b.writeUInt32LE(v)],
  s4be: [4, (b, i) => b.readInt32BE(i), (b, v) => b.writeInt32BE(v)],
  s4le: [4, (b, i) => b.readInt32LE(i), (b, v) => b.writeInt32LE(v)],
};
const numType = (t: unknown) => (typeof t === 'string' && Object.hasOwn(NUM, t) ? NUM[t as NumT] : null);

const hexBuf = (h: unknown): Buffer => {
  if (typeof h !== 'string') fail('bad_hex');
  const b = Buffer.from(h as string, 'hex');
  return b.length * 2 === (h as string).length ? b : fail('bad_hex');
};
const num = (v: unknown): number => {
  const n = typeof v === 'number' ? v : typeof v === 'string' && v.trim() !== '' ? Number(v) : NaN;
  return Number.isFinite(n) ? n : fail('not_a_number');
};
const int = (v: unknown): number => (Number.isInteger(v) ? (v as number) : fail('bad_def'));

// Posición absoluta en la trama (negativa = desde el final) con verificación de rango.
function pos(frame: Buffer, at: unknown, len: number): number {
  const p = int(at) < 0 ? frame.length + (at as number) : (at as number);
  return p < 0 || p + len > frame.length ? fail('out_of_range') : p;
}

// ── Framing de stream: tramas partidas, pegadas y basura ────────────────────
export function createFramer(framing: any): { push(chunk: Buffer): Buffer[] } {
  let buf = Buffer.alloc(0);
  let start: Buffer, end: Buffer | null, lenT: ReturnType<typeof numType>;
  try {
    start = hexBuf(framing?.start);
    end = framing?.end === undefined ? null : hexBuf(framing.end);
    lenT = framing?.type === 'length' ? numType(framing.len_type) : null;
    if (!start.length || (framing?.type === 'delimiter' ? !end?.length : !lenT)) fail('bad_framing');
  } catch {
    return { push: () => [] }; // definición inválida: no produce tramas
  }
  const next = (): Buffer | null => {
    for (;;) { // cada vuelta sin trama descarta bytes: termina siempre
      const s = buf.indexOf(start);
      if (s < 0) { buf = buf.subarray(Math.max(0, buf.length - start.length + 1)); return null; }
      buf = buf.subarray(s);
      if (framing.type === 'delimiter') {
        // Trama = último inicio antes del primer fin (los inicios previos sin fin eran basura). Lineal.
        const e = buf.indexOf(end!, start.length);
        if (e < 0) {
          buf = buf.subarray(buf.lastIndexOf(start));
          if (buf.length <= MAX_FRAME) return null; // esperando el fin
          buf = buf.subarray(1);
          continue;
        }
        const f = buf.subarray(buf.subarray(0, e).lastIndexOf(start), e + end!.length);
        buf = buf.subarray(e + end!.length);
        if (f.length > MAX_FRAME) continue;
        return f;
      }
      const at = Number(framing.len_at), [size, read] = lenT!;
      if (buf.length < at + size) return null;
      const total = read(buf, at) + Number(framing.len_add ?? 0);
      const bad = !Number.isInteger(total) || total < at + size || total > MAX_FRAME;
      if (!bad && buf.length < total) return null;
      if (bad || (end && !buf.subarray(total - end.length, total).equals(end))) { buf = buf.subarray(1); continue; }
      const f = buf.subarray(0, total);
      buf = buf.subarray(total);
      return f;
    }
  };
  return {
    push(chunk) {
      buf = Buffer.concat([buf, chunk]);
      const out: Buffer[] = [];
      for (let f = next(); f; f = next()) out.push(Buffer.from(f));
      return out;
    },
  };
}

// ── Decodificación de una trama ──────────────────────────────────────────────
type Ctx = { frame: Buffer; parts: string[] | null; ops: number; rec: Record<string, unknown> };
const tick = (c: Ctx) => { if (++c.ops > MAX_OPS) fail('too_many_ops'); };

function extract(f: any, c: Ctx): unknown {
  tick(c);
  if (c.parts) {
    const idxs: unknown[] = Array.isArray(f?.idx) ? f.idx : [f?.idx];
    let v: unknown = idxs.map((i) => { const p = c.parts![int(i)]; return typeof p === 'string' ? p : fail('missing_field'); }).join('');
    if (f.type === 'hex') v = (v as string).length <= 8 ? num('0x' + v) : fail('not_a_number');
    else if (f.type !== undefined && f.type !== 'str') fail('bad_def');
    return v;
  }
  const t = numType(f?.type);
  if (t) return t[1](c.frame, pos(c.frame, f.at, t[0]));
  const len = int(f?.len);
  if (len < 1 || len > MAX_FRAME) fail('bad_def');
  const b = c.frame.subarray(pos(c.frame, f.at, len)).subarray(0, len);
  if (f.type === 'str') return b.toString('latin1');
  if (f.type === 'hex') return b.toString('hex');
  if (f.type !== 'bcd') fail('bad_def');
  const d = b.toString('hex');
  for (const ch of d) if (ch > '9') fail('bad_bcd');
  return f.digits === undefined ? d : d.slice(-int(f.digits));
}

function datetime(v: unknown, fmt: unknown, hex: boolean): string {
  const s = String(v);
  if (typeof fmt !== 'string' || s.length !== fmt.length) fail('bad_datetime');
  const get = (tok: string) => {
    const i = (fmt as string).indexOf(tok);
    if (i < 0) fail('bad_def');
    const n = hex ? parseInt(s.slice(i, i + 2), 16) : Number(s.slice(i, i + 2));
    return Number.isInteger(n) ? n : fail('bad_datetime');
  };
  const [Y, M, D, h, m, sec] = ['YY', 'MM', 'DD', 'hh', 'mm', 'ss'].map(get);
  const d = new Date(Date.UTC(2000 + Y, M - 1, D, h, m, sec));
  if (d.getUTCMonth() !== M - 1 || d.getUTCDate() !== D || h > 23 || m > 59 || sec > 59) fail('bad_datetime');
  return d.toISOString();
}

function op(o: any, v: unknown, c: Ctx): unknown {
  tick(c);
  if (!o || typeof o !== 'object') return fail('bad_def');
  if ('mul' in o) return num(v) * num(o.mul);
  if ('add' in o) return num(v) + num(o.add);
  if ('bit' in o) return (num(v) >>> int(o.bit)) & 1;
  if ('mask' in o) return (num(v) & int(o.mask)) >>> 0;
  if ('enum' in o) {
    const m = o.enum && typeof o.enum === 'object' ? o.enum : fail('bad_def');
    const k = String(v);
    return Object.hasOwn(m, k) ? m[k] : Object.hasOwn(m, '_') ? m._ : null;
  }
  if ('nmea' in o) { const n = num(v), d = Math.trunc(n / 100); return d + (n - d * 100) / 60; }
  if ('datetime' in o) return datetime(v, o.datetime, o.hex === true);
  if ('neg_if' in o) {
    const f = o.neg_if?.field;
    if (typeof f !== 'string') fail('bad_def');
    return String(c.rec[f]) === String(o.neg_if.eq) ? -num(v) : num(v);
  }
  return fail('bad_op');
}

const TOP: Record<string, Set<string> | null> = {
  position: new Set(['ts', 'lat', 'lon', 'speed', 'heading', 'altitude', 'satellites']),
  event: new Set(['ts', 'lat', 'lon']),
  status: null,
};
const NUMERIC = new Set(['lat', 'lon', 'speed', 'heading', 'altitude', 'satellites']);
const round = (v: unknown) => (typeof v === 'number' ? Math.round(v * 1e6) / 1e6 : v);

function emit(e: any, rec: Record<string, unknown>): Msg | null {
  const kind = e?.kind;
  if (typeof kind !== 'string' || !Object.hasOwn(TOP, kind)) fail('bad_def');
  const top = TOP[kind];
  const m: Msg = { kind }, extra: Msg = {};
  for (const [k, v] of Object.entries(rec)) {
    if (k.startsWith('_') || k === 'type') continue;
    const val = NUMERIC.has(k) ? round(num(v)) : round(v);
    if (!top || top.has(k)) m[k] = val; else extra[k] = val;
  }
  if (kind === 'event') {
    m.type = e.type ?? rec.type;
    if (m.type == null) return null; // p.ej. byte de alarma sin alarma
  }
  if (top && Object.keys(extra).length) m[kind === 'position' ? 'attributes' : 'payload'] = extra;
  return m;
}

function buildAck(t: any, rec: Record<string, unknown>): Buffer {
  const hex = Array.isArray(t?.hex);
  const parts: unknown[] = hex ? t.hex : Array.isArray(t?.ascii) ? t.ascii : fail('bad_def');
  const out: Buffer[] = [];
  for (const p of parts) {
    if (typeof p === 'string') out.push(hex ? hexBuf(p) : Buffer.from(p, 'latin1'));
    else if (p && typeof p === 'object' && 'field' in p) {
      const v = rec[String((p as any).field)];
      if (v === undefined) fail('missing_field');
      const nt = numType((p as any).type);
      if (nt) { const b = Buffer.alloc(nt[0]); nt[2](b, num(v)); out.push(b); }
      else out.push(Buffer.from(String(v), 'latin1'));
    } else if (p && typeof p === 'object' && 'crc16_x25' in p) {
      const b = Buffer.alloc(2);
      b.writeUInt16BE(crc16x25(Buffer.concat(out).subarray(int((p as any).crc16_x25))));
      out.push(b);
    } else fail('bad_def');
  }
  const ack = Buffer.concat(out);
  return ack.length > MAX_FRAME ? fail('bad_def') : ack;
}

export function decode(def: any, frame: Buffer, session: { identifier?: string | null } = {}): Result {
  try {
    if (frame.length > MAX_FRAME) fail('frame_too_large');
    if (!def || typeof def !== 'object' || !Array.isArray(def.messages)) fail('bad_def');
    const c: Ctx = { frame, parts: null, ops: 0, rec: Object.create(null) };

    if (def.checksum) {
      const k = def.checksum;
      if (k.type !== 'crc16_x25') fail('bad_def');
      const from = pos(frame, k.from, 0), to = pos(frame, k.to, 0), at = pos(frame, k.at, 2);
      if (to < from) fail('out_of_range');
      if (crc16x25(frame.subarray(from, to)) !== frame.readUInt16BE(at)) fail('checksum');
    }
    if (def.encoding === 'ascii') {
      let b = frame;
      if (def.framing?.type === 'delimiter') {
        const s = hexBuf(def.framing.start), e = hexBuf(def.framing.end);
        if (b.subarray(0, s.length).equals(s)) b = b.subarray(s.length);
        if (b.length >= e.length && b.subarray(b.length - e.length).equals(e)) b = b.subarray(0, b.length - e.length);
      }
      c.parts = b.toString('latin1').split(typeof def.split === 'string' && def.split ? def.split : fail('bad_def'), 256);
    } else if (def.encoding !== 'binary') fail('bad_def');

    const sel = String(extract(def.match, c));
    const m = def.messages.find((x: any) => [].concat(x?.when).map(String).includes(sel));
    let identifier = session.identifier ?? null;
    if (!m) return { ok: true, messages: [], ack: null, identifier, login: false };

    for (const f of Array.isArray(m.fields) ? m.fields : []) {
      if (typeof f?.name !== 'string') fail('bad_def');
      let v = extract(f, c);
      for (const o of Array.isArray(f.ops) ? f.ops : f.ops === undefined ? [] : fail('bad_def')) v = op(o, v, c);
      c.rec[f.name] = v;
    }
    const login = typeof m.session?.set_identifier === 'string';
    if (login) {
      const id = c.rec[m.session.set_identifier];
      identifier = typeof id === 'string' && id.length >= 4 && id.length <= 32 ? id : fail('bad_identifier');
    }
    const messages = (m.emit === undefined ? [] : [].concat(m.emit)).map((e) => emit(e, c.rec)).filter((x): x is Msg => x !== null);
    return { ok: true, messages, ack: m.ack ? buildAck(m.ack, c.rec) : null, identifier, login };
  } catch (e) {
    return { ok: false, error: e instanceof DslError ? e.message : 'internal' };
  }
}
