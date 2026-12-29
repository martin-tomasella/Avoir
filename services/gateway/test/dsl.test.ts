import { test } from 'node:test';
import assert from 'node:assert/strict';
import { crc16x25, createFramer, decode, MAX_FRAME } from '../src/dsl.ts';
import { loadDef } from './golden/load.ts';

const gt06 = loadDef('gt06'), h02 = loadDef('h02');
const LOGIN = Buffer.from('78780d0103590000000000010001ab7c0d0a', 'hex');
const HB = Buffer.from('78780a1346060400020003a97d0d0a', 'hex');
const V1 = Buffer.from('*HQ,865205030000001,V1,123519,A,3436.0000,S,05822.8000,W,010.00,090,051226,FFFFFBFF,722,07,0,0,6#');

test('crc16_x25: valor de control y ejemplo de la doc GT06', () => {
  assert.equal(crc16x25(Buffer.from('123456789')), 0x906e);
  assert.equal(crc16x25(Buffer.from('05010001', 'hex')), 0xd9dc);
});

test('framer length: partida, pegada y con basura', () => {
  const f = createFramer(gt06.framing);
  const stream = Buffer.concat([Buffer.from('ff00787800', 'hex'), LOGIN, HB, Buffer.from('aa', 'hex')]);
  const out: Buffer[] = [];
  for (let i = 0; i < stream.length; i += 3) out.push(...f.push(stream.subarray(i, i + 3)));
  assert.deepEqual(out.map((b) => b.toString('hex')), [LOGIN.toString('hex'), HB.toString('hex')]);
});

test('framer length: largo absurdo o fin incorrecto resincroniza', () => {
  const f = createFramer(gt06.framing);
  const badEnd = Buffer.from(LOGIN); badEnd[badEnd.length - 1] = 0;
  assert.deepEqual(f.push(Buffer.concat([badEnd, LOGIN])).map((b) => b.toString('hex')), [LOGIN.toString('hex')]);
});

test('framer delimiter: partida, pegada, basura y inicio repetido', () => {
  const f = createFramer(h02.framing);
  const out = [...f.push(Buffer.from('basura*HQ,roto*HQ,1,XT#*HQ,2')), ...f.push(Buffer.from(',XT#zz'))];
  assert.deepEqual(out.map(String), ['*HQ,1,XT#', '*HQ,2,XT#']);
});

test('framer delimiter: sin fin más allá de MAX_FRAME descarta y sigue', () => {
  const f = createFramer(h02.framing);
  assert.deepEqual(f.push(Buffer.from('*' + 'x'.repeat(MAX_FRAME + 10))), []);
  assert.deepEqual(f.push(V1).map(String), [V1.toString()]);
});

test('decode: trama > MAX_FRAME → error, definición rota → error (no lanza)', () => {
  assert.deepEqual(decode(gt06, Buffer.alloc(MAX_FRAME + 1)), { ok: false, error: 'frame_too_large' });
  assert.equal(decode({} as any, LOGIN).ok, false);
  assert.equal(decode(null as any, LOGIN).ok, false);
  assert.equal(decode({ encoding: 'binary', match: { at: 0, type: 'u1' }, messages: [{ when: 120, fields: [{ name: 'x', at: 0, type: 'u1', ops: [{ eval: '1' }] }] }] }, LOGIN).ok, false);
});

test('decode: tope de operaciones', () => {
  const ops = Array.from({ length: 5000 }, () => ({ add: 1 }));
  const def = { encoding: 'binary', match: { at: 0, type: 'u1' }, messages: [{ when: 120, fields: [{ name: 'x', at: 0, type: 'u1', ops }] }] };
  assert.deepEqual(decode(def, LOGIN), { ok: false, error: 'too_many_ops' });
});

test('decode: un campo __proto__ no contamina objetos', () => {
  const def = { encoding: 'ascii', split: ',', match: { idx: 0 }, messages: [{ when: 'a', fields: [{ name: '__proto__', idx: 1 }], emit: { kind: 'status' } }] };
  const r = decode(def, Buffer.from('a,x'));
  assert.ok(r.ok);
  assert.equal(({} as any).x, undefined);
});

test('framer: 1 MB de basura con inicios falsos no desborda la pila', () => {
  const junk = Buffer.alloc(1 << 20, Buffer.from('7878ff', 'hex'));
  assert.deepEqual(createFramer(gt06.framing).push(Buffer.concat([junk, LOGIN, Buffer.alloc(300)])).map((b) => b.toString('hex')), [LOGIN.toString('hex')]);
  const junk2 = Buffer.alloc(1 << 20, '*');
  assert.deepEqual(createFramer(h02.framing).push(Buffer.concat([junk2, V1])).map(String), [V1.toString()]);
});
