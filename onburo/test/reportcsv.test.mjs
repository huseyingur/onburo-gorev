// Çalıştırma: cd onburo && node --test test/reportcsv.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { reportCsv } from '../lib/reportcsv.js';

const govde = rows => reportCsv('Bu hafta', rows).slice(1).split('\r\n');

test('reportCsv: başlık satırı ve BOM', () => {
  assert.equal(reportCsv('Bu hafta', []).charCodeAt(0), 0xFEFF);
  assert.equal(govde([])[0], 'Personel;Toplam;Tamamlanan;Açık;İptal;Geciken');
});

test('reportCsv: satır sırası sütunlarla eşleşir, verilen sıra korunur', () => {
  const rows = [
    { id: 2, name: 'Zeynep', n: 5, done: 3, open: 1, can: 1, late: 0 },
    { id: 1, name: 'Ayşe Demir', n: 0, done: 0, open: 0, can: 0, late: 0 },
  ];
  assert.deepEqual(govde(rows).slice(1), ['Zeynep;5;3;1;1;0', 'Ayşe Demir;0;0;0;0;0']);
});

test('reportCsv: noktalı virgül veya tırnak içeren ad tırnaklanır', () => {
  const rows = [{ id: 1, name: 'Ali "Can"; Oğlu', n: 1, done: 0, open: 1, can: 0, late: 0 }];
  assert.equal(govde(rows)[1], '"Ali ""Can""; Oğlu";1;0;1;0;0');
});

test('reportCsv: boş liste yalnızca başlık verir', () => {
  assert.equal(govde([]).filter(Boolean).length, 1);
});
