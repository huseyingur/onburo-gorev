// Çalıştırma: cd onburo && node --test test/util.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { completerName, templateKey } from '../lib/util.js';
import { taskFromTemplate } from '../lib/recurrence.js';

test('completerName: bilinen kişinin adını verir', () => {
  assert.equal(completerName({ u1: 'Ayşe Demir' }, 'u1'), 'Ayşe Demir');
});

test('completerName: tamamlayan boşsa sistem kapatmıştır', () => {
  assert.equal(completerName({ u1: 'Ayşe Demir' }, null), 'Sistem');
});

test('completerName: kimlik var ama ad listesinde yoksa Bilinmiyor', () => {
  assert.equal(completerName({ u1: 'Ayşe Demir' }, 'silinmis-kisi'), 'Bilinmiyor');
});

test('görev bağlantısı: şablondan göreve taşınır, gruplamada ayırır', () => {
  const t = { id: 1, title: 'Sayım', shift: 'A', recurrence: 'weekly', weekdays: [7] };
  assert.equal(taskFromTemplate({ ...t, link: 'talep' }, '2027-01-04').link, 'talep');
  assert.equal(taskFromTemplate(t, '2027-01-04').link, null);
  assert.notEqual(templateKey({ ...t, link: 'talep' }), templateKey(t));
  assert.equal(templateKey({ ...t, link: null }), templateKey(t));
});

test('deptOf ve inDept', async () => {
  const { deptOf, inDept } = await import('../lib/util.js')
  assert.equal(deptOf('shift_leader'), 'resepsiyon')
  assert.equal(deptOf('buggy'), 'bellboy_buggy')
  assert.equal(deptOf('manager'), null)
  assert.equal(inDept(null, [], ''), true)                              // filtre yok
  assert.equal(inDept(['rezidans'], ['bellboy'], 'rezidans'), true)      // audience önceliklidir
  assert.equal(inDept(['rezidans'], ['bellboy'], 'bellboy_buggy'), false)
  assert.equal(inDept(null, ['bellboy'], 'bellboy_buggy'), true)         // audience yoksa atanan
  assert.equal(inDept([], [], 'resepsiyon'), false)                      // ikisi de yoksa yalnızca "Tümü"
})
