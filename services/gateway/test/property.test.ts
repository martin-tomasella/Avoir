// Propiedad: decode y el framer nunca lanzan, con entradas aleatorias (semilla fija, sin dependencias).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createFramer, decode } from '../src/dsl.ts';
import { loadDef, inputBuf, loadCases } from './golden/load.ts';

function rng(seed: number) { // mulberry32
  return () => { seed = (seed + 0x6d2b79f5) | 0; let t = Math.imul(seed ^ (seed >>> 15), 1 | seed); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 2 ** 32; };
}

test('500 iteraciones: decode y framer nunca lanzan', () => {
  const r = rng(20261205);
  const int = (n: number) => Math.floor(r() * n);
  const defs = [loadDef('gt06'), loadDef('h02')];
  const seeds = ['gt06', 'h02'].flatMap((p) => loadCases(`${p}.json`).map((c: any) => inputBuf(c.input)));
  const junk = [null, 0, -1, 1e9, 'x', [], {}, { mul: 'a' }, { datetime: 'YY' }, { neg_if: {} }, { enum: null }, { bit: 99 }];
  for (let i = 0; i < 500; i++) {
    let buf: Buffer;
    if (i % 3 === 0) buf = Buffer.from(Array.from({ length: int(64) }, () => int(256)));
    else { buf = Buffer.from(seeds[int(seeds.length)]); for (let k = 0; k <= int(4); k++) if (buf.length) buf[int(buf.length)] = int(256); buf = buf.subarray(0, int(buf.length + 1)); }
    let def = defs[int(2)];
    if (i % 5 === 0) { // definición mutada: un valor cualquiera reemplazado por basura
      def = structuredClone(def);
      const m = def.messages[int(def.messages.length)];
      const f = m.fields?.[int(m.fields.length)];
      if (f) (f as any)[['at', 'type', 'len', 'idx', 'ops'][int(5)]] = junk[int(junk.length)];
    }
    const res = decode(def, buf, { identifier: null });
    assert.equal(typeof res.ok, 'boolean');
    const fr = createFramer(def.framing);
    for (let p = 0; p < buf.length; p += 1 + int(8)) fr.push(buf.subarray(p, p + 8));
  }
});
