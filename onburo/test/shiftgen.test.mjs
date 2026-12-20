// Çalıştırma: cd onburo && node --test test/shiftgen.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { gridFromPlan } from '../lib/shiftgen.js';

const row = (staff_id, plan_date, o = {}) => ({ staff_id, plan_date, start_code: null, end_code: null, absence_code: null, block: null, ...o });

test('gridFromPlan: tek vardiya kodu ve boş blok', () => {
  const g = gridFromPlan([row('s1', '2026-12-21', { start_code: 'A', end_code: 'A' })]);
  assert.deepEqual(g, { s1: { '2026-12-21': { v: 'A', block: '' } } });
});

test('gridFromPlan: bölünmüş kod D-B gidiş dönüşte korunur', () => {
  const g = gridFromPlan([row('s1', '2026-12-21', { start_code: 'D', end_code: 'B' })]);
  assert.equal(g.s1['2026-12-21'].v, 'D-B');
});

test('gridFromPlan: izin kodu absence_code olarak gelir', () => {
  const g = gridFromPlan([row('s1', '2026-12-22', { absence_code: 'Y.I' })]);
  assert.equal(g.s1['2026-12-22'].v, 'Y.I');
});

test('gridFromPlan: blok korunur', () => {
  const g = gridFromPlan([row('s1', '2026-12-21', { start_code: 'C', end_code: 'C', block: 'B' })]);
  assert.equal(g.s1['2026-12-21'].block, 'B');
});

test('gridFromPlan: iki kişi iki gün doğru anahtarlanır', () => {
  const g = gridFromPlan([
    row('s1', '2026-12-21', { start_code: 'A', end_code: 'A' }),
    row('s1', '2026-12-22', { absence_code: 'OFF' }),
    row('s2', '2026-12-21', { start_code: 'B', end_code: 'B' })
  ]);
  assert.deepEqual(Object.keys(g).sort(), ['s1', 's2']);
  assert.deepEqual(Object.keys(g.s1).sort(), ['2026-12-21', '2026-12-22']);
  assert.equal(g.s2['2026-12-21'].v, 'B');
});

test('gridFromPlan: boş dizi boş nesne verir', () => {
  assert.deepEqual(gridFromPlan([]), {});
});
