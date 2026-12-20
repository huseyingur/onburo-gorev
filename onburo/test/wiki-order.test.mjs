// Çalıştırma: cd onburo && node --test test/wiki-order.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { moveInCategory } from '../lib/wiki/order.js';

const s = (id, sort_order, category = 'prosedur', title = id) => ({ id, sort_order, category, title });

test('ortadaki satır yukarı: iki satır yer değiştirir', () => {
  const r = moveInCategory([s('a', 0), s('b', 1), s('c', 2)], 'b', -1);
  assert.deepEqual(r, [{ id: 'b', sort_order: 0 }, { id: 'a', sort_order: 1 }]);
});

test('ortadaki satır aşağı', () => {
  const r = moveInCategory([s('a', 0), s('b', 1), s('c', 2)], 'b', 1);
  assert.deepEqual(r, [{ id: 'c', sort_order: 1 }, { id: 'b', sort_order: 2 }]);
});

test('ilk satır yukarı ve son satır aşağı: değişiklik yok', () => {
  const liste = [s('a', 0), s('b', 1), s('c', 2)];
  assert.deepEqual(moveInCategory(liste, 'a', -1), []);
  assert.deepEqual(moveInCategory(liste, 'c', 1), []);
});

test('boşluklu sıra numaraları 0..n-1\'e sıkışır', () => {
  const r = moveInCategory([s('a', 0), s('b', 5), s('c', 9)], 'c', -1);
  assert.deepEqual(r, [{ id: 'c', sort_order: 1 }, { id: 'b', sort_order: 2 }]);
});

test('başka kategorinin satırlarına dokunulmaz', () => {
  const liste = [s('a', 0), s('x', 0, 'acil'), s('b', 1), s('y', 1, 'acil'), s('c', 2)];
  const r = moveInCategory(liste, 'b', -1);
  assert.deepEqual(r, [{ id: 'b', sort_order: 0 }, { id: 'a', sort_order: 1 }]);
  assert.ok(r.every((x) => !['x', 'y'].includes(x.id)));
});

test('eşit sıra numarasında başlığa göre sıralanır', () => {
  const liste = [s('b', 0, 'prosedur', 'Beta'), s('a', 0, 'prosedur', 'Alfa'), s('c', 0, 'prosedur', 'Çeta')];
  // sıra: Alfa, Beta, Çeta → Çeta yukarı: Alfa, Çeta, Beta
  const r = moveInCategory(liste, 'c', -1);
  assert.deepEqual(r, [{ id: 'c', sort_order: 1 }, { id: 'b', sort_order: 2 }]);
});

test('arşivli satırlar sıraya katılmaz; arşivli satır taşınamaz', () => {
  const liste = [s('a', 0), { ...s('z', 1), archived_at: '2026-01-01T00:00:00Z' }, s('b', 2)];
  assert.deepEqual(moveInCategory(liste, 'b', -1), [{ id: 'b', sort_order: 0 }, { id: 'a', sort_order: 1 }]);
  assert.deepEqual(moveInCategory(liste, 'z', -1), []);
});

test('bilinmeyen id, geçersiz yön ve bozuk girdi: boş', () => {
  const liste = [s('a', 0), s('b', 1)];
  assert.deepEqual(moveInCategory(liste, 'yok', -1), []);
  assert.deepEqual(moveInCategory(liste, 'a', 0), []);
  assert.deepEqual(moveInCategory(liste, 'a', 2), []);
  assert.deepEqual(moveInCategory(null, 'a', 1), []);
});

test('girdiyi değiştirmez', () => {
  const liste = [s('a', 0), s('b', 1)];
  const kopya = JSON.parse(JSON.stringify(liste));
  moveInCategory(liste, 'b', -1);
  assert.deepEqual(liste, kopya);
});
