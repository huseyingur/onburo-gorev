import test from 'node:test';
import assert from 'node:assert/strict';
import { isFresh, splitToday, opDayStartIso } from '../lib/today.js';
import { closingSoon } from '../lib/closing.js';

const now = new Date('2026-12-22T12:00:00Z');
const t = o => ({ status: 'open', created_at: '2026-12-22T09:00:00Z', ...o });

test('Yeni işareti 8 saat', () => {
  assert.equal(isFresh(t({}), now), true);
  assert.equal(isFresh(t({ created_at: '2026-12-22T03:59:00Z' }), now), false);
  assert.equal(isFresh(t({ template_id: 1 }), now), false);
});

test('gecikenler en eskiden, tamamlananlar ayrı', () => {
  const s = splitToday([t({ id: 1, due_at: '2026-12-22T11:00:00Z' }), t({ id: 2, due_at: '2026-12-21T11:00:00Z' }),
    t({ id: 3, due_at: '2026-12-23T11:00:00Z' }), t({ id: 4, status: 'done' })], now);
  assert.deepEqual([s.late, s.open, s.done].map(l => l.map(x => x.id)), [[2, 1], [3], [4]]);
});

test('operasyon günü başlangıcı yaz ve kış saatinde', () => {
  assert.equal(opDayStartIso('2026-12-22'), '2026-12-22T06:00:00.000Z');
  assert.equal(opDayStartIso('2026-07-01'), '2026-07-01T05:00:00.000Z');
});

test('vardiya kapatma saatleri', () => {
  for (const [z, want] of [['12:00', true], ['11:59', false], ['14:59', true], ['15:00', false], ['22:30', true], ['23:00', false], ['04:00', true], ['07:00', false]])
    assert.equal(closingSoon(new Date(`2026-12-22T${z}:00Z`)), want, z);
});
