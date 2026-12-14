import test from 'node:test';
import assert from 'node:assert/strict';
import { verifyEntry, reconcile } from '../lib/kayit/verify.js';

const pms = [
  { room_no: '512', guests: 'AHMET GUR', agency: 'A' },
  { room_no: '612', guests: 'AHMET GURSOY / AYSE GURSOY', agency: 'A' },
  { room_no: '710', guests: 'SELIM ÇELIK', agency: 'B' },
  { room_no: '711', guests: 'ENGIN  OZGENC / SEMIHA OZGENC', agency: 'B' }
];

test('birebir uyum: Türkçe karakter, çift boşluk, sıra ve unvan fark etmez', () => {
  assert.equal(verifyEntry({ room: '710', name: 'Selim Çelik' }, pms).sonuc, 'uyumlu');
  assert.equal(verifyEntry({ room: '710', name: 'CELIK Selim' }, pms).sonuc, 'uyumlu');
  assert.equal(verifyEntry({ room: '711', name: 'Bay Engin Ozgenc' }, pms).sonuc, 'uyumlu');
  assert.equal(verifyEntry({ room: ' 512 ', name: 'ahmet gur' }, pms).sonuc, 'uyumlu');
});

test('hata 3: belgede Mehmet Demir, PMS 710 odasında Selim Çelik -> kırmızı', () => {
  const r = verifyEntry({ room: '710', name: 'Mehmet Demir' }, pms);
  assert.equal(r.sonuc, 'farkli');
  assert.deepEqual(r.pmsNames, ['SELIM ÇELIK']);
});

test('hata 2: 512 Ahmet Gur ↔ 612 Ahmet Gursoy', () => {
  // doğru oda: yeşil
  assert.equal(verifyEntry({ room: '512', name: 'Ahmet Gur' }, pms).sonuc, 'uyumlu');
  // Gur için 612 girilirse: isim başka odada birebir eşleşiyor -> kırmızı ve doğru oda önerilir
  const wrong = verifyEntry({ room: '612', name: 'Ahmet Gur' }, pms);
  assert.equal(wrong.sonuc, 'farkli');
  assert.deepEqual(wrong.suggestions, [{ room_no: '512', name: 'AHMET GUR' }]);
  // Gursoy için 512 girilirse de kırmızı değil sarı değil: doğru oda 612 önerilir
  const wrong2 = verifyEntry({ room: '512', name: 'Ahmet Gursoy' }, pms);
  assert.equal(wrong2.sonuc, 'farkli');
  assert.equal(wrong2.suggestions[0].room_no, '612');
});

test('yalnızca soyadı uyuşan kayıt onaylanamaz (aynı soyadlı aile bireyi)', () => {
  assert.equal(verifyEntry({ room: '612', name: 'Gursoy' }, pms).sonuc, 'farkli');            // tek kelime
  assert.equal(verifyEntry({ room: '612', name: 'Mehmet Gursoy' }, pms).sonuc, 'farkli');     // ad farklı, soyad aynı
  assert.equal(verifyEntry({ room: '710', name: 'Selim Yildiz' }, pms).sonuc, 'farkli');      // ad aynı, soyad farklı
  assert.match(verifyEntry({ room: '612', name: 'Gursoy' }, pms).message, /Tek kelime/);
});

test('sarı: ad birebir, soyadda yazım hatası veya ek ad farkı', () => {
  assert.equal(verifyEntry({ room: '710', name: 'Selim Celi' }, pms).sonuc, 'benzer');
  assert.equal(verifyEntry({ room: '710', name: 'Selim Celikk' }, pms).sonuc, 'benzer');
  const p2 = [{ room_no: '1', guests: 'AHMET CAN GURSOY' }];
  assert.equal(verifyEntry({ room: '1', name: 'Ahmet Gursoy' }, p2).sonuc, 'benzer'); // ikinci ad eksik
  assert.equal(verifyEntry({ room: '1', name: 'Can Gursoy' }, p2).sonuc, 'benzer');
});

test('çok kişili odada herhangi bir misafir eşleşir', () => {
  const r = verifyEntry({ room: '612', name: 'Ayse Gursoy' }, pms);
  assert.equal(r.sonuc, 'uyumlu'); assert.equal(r.matched, 'AYSE GURSOY');
});

test('"check-in alındı mı?" (listede_yok) yalnızca oda VE isim listede yoksa', () => {
  const none = verifyEntry({ room: '999', name: 'Zeki Murat' }, pms);
  assert.equal(none.sonuc, 'listede_yok'); assert.match(none.message, /Check-in yapıldı mı/);
  // oda listede yok ama isim başka odada: check-in uyarısı yok, doğru oda önerilir
  const moved = verifyEntry({ room: '999', name: 'Selim Celik' }, pms);
  assert.equal(moved.sonuc, 'farkli');
  assert.deepEqual(moved.suggestions, [{ room_no: '710', name: 'SELIM ÇELIK' }]);
  // oda listede, isim farklı: check-in uyarısı yok
  assert.equal(verifyEntry({ room: '710', name: 'Zeki Murat' }, pms).sonuc, 'farkli');
});

test('boş giriş', () => {
  assert.equal(verifyEntry({ room: '', name: 'X' }, pms).sonuc, 'hata');
  assert.equal(verifyEntry({ room: '512', name: '  ' }, pms).sonuc, 'hata');
});

test('mutabakat: onaysız PMS odaları ve açık istisnalar', () => {
  const entries = [
    { tur: 'onay', oda_no: '512' }, { tur: 'onay', oda_no: '710' },
    { tur: 'istisna', oda_no: '999', durum: 'acik' }, { tur: 'istisna', oda_no: '888', durum: 'kapandi' }
  ];
  const r = reconcile(pms, entries);
  assert.deepEqual([r.total, r.confirmed], [4, 2]);
  assert.deepEqual(r.missing.map(x => x.room_no), ['612', '711']);
  assert.equal(r.openExceptions.length, 1); assert.equal(r.closedExceptions.length, 1);
});

import { buildKayitReportHtml } from '../lib/kayit/report.js';
test('PDF rapor: bölümler, Türkçe karakter ve kaçış', () => {
  const sess = { kontrol_tarihi: '2026-12-13', created_by: 'u1', created_at: '2026-12-13T05:00:00Z', status: 'kapali', closed_by: 'u2', closed_at: '2026-12-13T12:00:00Z' };
  const entries = [
    { tur: 'onay', oda_no: '512', girilen_isim: 'Ahmet Gur', pms_isim: 'AHMET GUR', sonuc: 'uyumlu', created_by: 'u1', created_at: '2026-12-13T06:00:00Z' },
    { tur: 'istisna', oda_no: '999', girilen_isim: 'ŞÜKRÜ <b>', sonuc: 'listede_yok', anahtar_verildi: true, note: 'not', durum: 'kapandi', kapatma_notu: "PMS'te check-in yapıldı", closed_by: 'u2', closed_at: '2026-12-13T11:00:00Z', created_by: 'u1', created_at: '2026-12-13T07:00:00Z' }
  ];
  const rec = reconcile(pms, entries);
  const h = buildKayitReportHtml({ sess, entries, rec, preparedBy: 'Bora', nameOf: id => ({ u1: 'Ayşe Şahin', u2: 'Bora' })[id], now: '2026-12-13T12:30:00Z' });
  for (const x of ['Kayıt Belgesi Kontrol Raporu', '13.12.2026', 'ŞÜKRÜ &lt;b&gt;', 'KAPANDI', 'Verildi', 'Belgesi onaylanmamış PMS odaları', 'Onaylanan odalar', 'Yönetici onayı:', 'AHMET GUR', 'Ayşe Şahin']) assert.ok(h.includes(x), x);
  assert.ok(h.includes('landscape'));
});
