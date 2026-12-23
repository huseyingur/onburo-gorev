import test from 'node:test';
import assert from 'node:assert/strict';
import { takeAttempt } from '../lib/ratelimit.js';

const admin = (rpcResult, count = 0) => ({
  rpc: async () => rpcResult,
  from: () => ({
    select: () => ({ eq: () => ({ gte: async () => ({ count }) }) }),
    insert: rows => ({ select: async () => ({ data: rows.map((_, i) => ({ id: i + 1 })) }) }),
  }),
});

test('fonksiyon sonucu: izin ve ret', async () => {
  assert.deepEqual(await takeAttempt(admin({ data: [7] }), ['u:a'], [5]), { ids: [7] });
  assert.deepEqual(await takeAttempt(admin({ data: null }), ['u:a'], [5]), { blocked: true });
});

test('v70 yoksa eski sayaç çalışır', async () => {
  const missing = { error: { code: 'PGRST202' } };
  assert.deepEqual(await takeAttempt(admin(missing, 5), ['u:a'], [5]), { blocked: true });
  assert.deepEqual(await takeAttempt(admin(missing, 4), ['u:a'], [5]), { ids: [1] });
});

test('başka hata yutulmaz', async () => {
  const r = await takeAttempt(admin({ error: { code: 'XX000' } }), ['u:a'], [5]);
  assert.equal(r.error.code, 'XX000');
});
