import { test } from 'node:test';
import assert from 'node:assert/strict';
import { decode } from '../src/dsl.ts';
import { caseFiles, loadCases, loadDef, inputBuf } from './golden/load.ts';

for (const file of caseFiles()) {
  for (const c of loadCases(file)) {
    test(`${file} · ${c.name}`, () => {
      const r = decode(loadDef(c.def), inputBuf(c.input), c.session);
      if (c.expect.error) return assert.deepEqual(r, { ok: false, error: c.expect.error });
      assert.ok(r.ok, JSON.stringify(r));
      assert.deepEqual(r.messages, c.expect.messages);
      assert.equal(r.ack ? r.ack.toString('hex') : null, c.expect.ack);
      assert.equal(r.identifier, c.expect.identifier);
    });
  }
}
