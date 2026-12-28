import test from 'node:test';
import assert from 'node:assert/strict';
import { navBlocks, menuKeys, membersOf } from '../lib/nav.js';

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

test('yakın sayfalar menüde tek öğe; yetkisi olmayan üye atlanır', () => {
  assert.deepEqual(menuKeys(['mine', 'shift', 'handover', 'kapat', 'checkin', 'ops', 'groups']), ['mine', 'handover', 'checkin', 'ops', 'groups']);
  assert.deepEqual(menuKeys(['mine', 'kapat', 'groups']), ['mine', 'kapat', 'groups']);
  assert.deepEqual(membersOf('kapat', ['handover', 'kapat']), ['handover', 'kapat']);
  assert.deepEqual(membersOf('checkin', ['checkin']), ['checkin']);
});
