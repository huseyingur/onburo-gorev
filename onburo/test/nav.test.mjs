import test from 'node:test';
import assert from 'node:assert/strict';
import { navBlocks } from '../lib/nav.js';

const pages = {
  mine: { group: 'Günlük' },
  shift: { group: 'Günlük', sub: 'Vardiya' },
  handover: { group: 'Günlük', sub: 'Vardiya' },
  bilgi: { group: 'Günlük' },
  users: { group: 'Sistem' }
};

test('Vardiya sayfaları tek alt blokta, sıra korunur', () => {
  assert.deepEqual(navBlocks(['mine', 'shift', 'handover', 'bilgi'], pages, 'Günlük'), [
    { sub: null, keys: ['mine'] }, { sub: 'Vardiya', keys: ['shift', 'handover'] }, { sub: null, keys: ['bilgi'] }
  ]);
});

test('alt bölüm yoksa tek blok; başka gruptaki anahtarlar elenir', () => {
  assert.deepEqual(navBlocks(['mine', 'users', 'bilgi'], pages, 'Günlük'), [{ sub: null, keys: ['mine', 'bilgi'] }]);
  assert.deepEqual(navBlocks(['users'], pages, 'Günlük'), []);
});
