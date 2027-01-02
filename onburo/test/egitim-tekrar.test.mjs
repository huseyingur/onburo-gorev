// Çalıştırma: cd onburo && node --test test/egitim-tekrar.test.mjs
// Düzenli eğitim (tekrar) ekran yardımcıları (lib/egitim/tekrar.js): saf işlevler. Kalan gün sunucudan gelir (Nicosia günü);
// tarayıcı saat dilimine bağlı tarih hesabı yapılmaz.
import test from 'node:test';
import assert from 'node:assert/strict';
import {
  tekrarDurumu, vadeMetni, tekrarSatiri, aralikGecerli, onizlemeMetni, isaretOnayMetni,
  sonrakiTekrarMetni, trTarih, raporKisiSatiri, isaretSatiri,
} from '../lib/egitim/tekrar.js';

const ATAMA = 'e9600000-0000-4000-8000-000000000004';
const BOLUM = 'e2000000-0000-4000-8000-000000000011';
const HATA = 'Tekrar aralığı 1 ile 60 ay arasında olmalı.';

test('tekrarDurumu: yaklaşıyor, süresi doldu, tekrar okunmalı etiketleri; güncel', () => {
  assert.equal(tekrarDurumu('yaklasiyor').etiket, 'Yaklaşıyor');
  assert.equal(tekrarDurumu('doldu').etiket, 'Süresi doldu');
  assert.equal(tekrarDurumu('okunmali').etiket, 'Tekrar okunmalı');
  assert.equal(tekrarDurumu('guncel').etiket, 'Güncel');
  for (const d of ['guncel', 'yaklasiyor', 'doldu', 'okunmali']) {
    assert.equal(tekrarDurumu(d).anahtar, d);
    assert.equal(typeof tekrarDurumu(d).ton, 'string');
  }
});

test('tekrarDurumu: bilinmeyen, boş ve yanlış türdeki girdi güncel sayılır (çökmez)', () => {
  for (const d of ['x', '', undefined, null, 5, {}, 'constructor', 'toString', '__proto__']) {
    assert.equal(tekrarDurumu(d).anahtar, 'guncel', String(d));
  }
});

test('vadeMetni: kalan gün metni', () => {
  assert.equal(vadeMetni(23), '23 gün kaldı');
  assert.equal(vadeMetni(1), '1 gün kaldı');
  assert.equal(vadeMetni(0), 'Bugün son gün');
  assert.equal(vadeMetni(-5), '5 gün geçti');
  assert.equal(vadeMetni(-1), '1 gün geçti');
});

test('vadeMetni: sayı değilse boş metin', () => {
  for (const k of [null, undefined, 'x', '5', NaN, Infinity, {}, []]) assert.equal(vadeMetni(k), '', String(k));
});

test('tekrarSatiri: başlamamış, notsuz öğe → Başla düğmesi, adres yok', () => {
  const s = tekrarSatiri({ assignment_id: null, section_id: BOLUM, bolum_adi: 'Yangın güvenliği', durum: 'doldu', vade: '2027-01-10', kalan: -5, basladi: false, isaret_notu: null });
  assert.equal(s.baslik, 'Yangın güvenliği');
  assert.equal(s.durum.anahtar, 'doldu');
  assert.equal(s.vade, '5 gün geçti');
  assert.equal(s.not, '');
  assert.deepEqual(s.dugme, { metin: 'Başla', href: null });
});

test('tekrarSatiri: okunmalı öğe notu aynen korunur (HTML olarak yorumlanmaz; metin olarak kalır)', () => {
  const not = 'Check-in adımı <b>değişti</b> & "yeni" form';
  const s = tekrarSatiri({ assignment_id: null, section_id: BOLUM, bolum_adi: 'Giriş', durum: 'okunmali', vade: '2027-01-03', kalan: 2, basladi: false, isaret_notu: not });
  assert.equal(s.durum.anahtar, 'okunmali');
  assert.equal(s.not, not);
  assert.equal(s.vade, '2 gün kaldı');
  assert.deepEqual(s.dugme, { metin: 'Başla', href: null });
});

test('tekrarSatiri: başlamış öğe → Devam et ve tekrar adresi', () => {
  const s = tekrarSatiri({ assignment_id: ATAMA, section_id: BOLUM, bolum_adi: 'Hijyen', durum: 'yaklasiyor', vade: '2027-02-01', kalan: 23, basladi: true, isaret_notu: null });
  assert.equal(s.vade, '23 gün kaldı');
  assert.deepEqual(s.dugme, { metin: 'Devam et', href: `#egitim/tekrar/${ATAMA}` });
});

test('tekrarSatiri: basladi true ama atama kimliği yoksa Başla düğmesi (adres uydurulmaz); bozuk girdi çökmez', () => {
  assert.deepEqual(tekrarSatiri({ assignment_id: null, basladi: true, bolum_adi: 'X', durum: 'doldu', kalan: 1 }).dugme, { metin: 'Başla', href: null });
  for (const o of [null, undefined, 5, 'x', {}]) {
    const s = tekrarSatiri(o);
    assert.equal(s.baslik, '');
    assert.equal(s.not, '');
    assert.equal(s.vade, '');
    assert.equal(s.durum.anahtar, 'guncel');
    assert.deepEqual(s.dugme, { metin: 'Başla', href: null });
  }
});

test('aralikGecerli: boş → aralık yok (geçerli)', () => {
  for (const g of ['', '   ', null, undefined]) {
    const r = aralikGecerli(g);
    assert.equal(r.ok, true, String(g));
    assert.equal(r.ay, null, String(g));
  }
});

test('aralikGecerli: tam sayı 1–60 geçerli; boşluklar atılır; sayı türü de olur', () => {
  assert.deepEqual({ ok: aralikGecerli('12').ok, ay: aralikGecerli('12').ay }, { ok: true, ay: 12 });
  assert.equal(aralikGecerli(' 12 ').ay, 12);
  assert.equal(aralikGecerli('1').ay, 1);
  assert.equal(aralikGecerli('60').ay, 60);
  assert.equal(aralikGecerli(12).ay, 12);
  assert.equal(aralikGecerli('012').ay, 12);
});

test('aralikGecerli: geçersizlerde veritabanıyla aynı hata metni', () => {
  for (const g of ['0', '61', '1.5', '1,5', 'abc', '-3', '+5', '1e1', '12 ay', 'NaN', 0, 61, 1.5, NaN, {}, true]) {
    const r = aralikGecerli(g);
    assert.equal(r.ok, false, String(g));
    assert.equal(r.hata, HATA, String(g));
  }
});

test('onizlemeMetni: sayılar cümle olur', () => {
  assert.equal(onizlemeMetni({ bitiren: 14, guncel: 9, yaklasan: 3, dolan: 2 }), 'Bölümü bitiren 14 kişi: güncel 9, yaklaşan 3, süresi dolan 2.');
  assert.equal(onizlemeMetni({ bitiren: 14, guncel: 9, yaklasan: 3, dolan: 2, okunmali: 0 }), 'Bölümü bitiren 14 kişi: güncel 9, yaklaşan 3, süresi dolan 2.');
});

test('onizlemeMetni: tekrar okunmalı olanlar varsa toplam tutsun diye eklenir', () => {
  assert.equal(onizlemeMetni({ bitiren: 14, guncel: 7, yaklasan: 3, dolan: 2, okunmali: 2 }), 'Bölümü bitiren 14 kişi: güncel 7, yaklaşan 3, süresi dolan 2, tekrar okunmalı 2.');
});

test('onizlemeMetni: kimse bitirmemişse; bozuk girdide boş metin', () => {
  assert.equal(onizlemeMetni({ bitiren: 0, guncel: 0, yaklasan: 0, dolan: 0 }), 'Bu bölümü bitirmiş kimse yok.');
  assert.equal(onizlemeMetni({ bitiren: 0 }), 'Bu bölümü bitirmiş kimse yok.');
  for (const o of [null, undefined, 5, 'x', {}, [], { bitiren: -1, guncel: 0, yaklasan: 0, dolan: 0 }, { bitiren: 1.5, guncel: 0, yaklasan: 0, dolan: 0 },
    { bitiren: '14', guncel: 9, yaklasan: 3, dolan: 2 }, { bitiren: 5, guncel: 9 }, { bitiren: 5, guncel: 1, yaklasan: 1, dolan: 1, okunmali: -1 }]) {
    assert.equal(onizlemeMetni(o), '', JSON.stringify(o));
  }
});

test('isaretOnayMetni: kaç kişiye atanacağını söyler', () => {
  assert.equal(isaretOnayMetni(14), 'Bu bölümü bitirmiş 14 kişiye atanacak.');
  assert.equal(isaretOnayMetni(1), 'Bu bölümü bitirmiş 1 kişiye atanacak.');
  assert.equal(isaretOnayMetni(0), 'Bu bölümü bitirmiş kimse yok.');
  for (const n of [null, undefined, -1, 1.5, '3', NaN]) assert.equal(isaretOnayMetni(n), '', String(n));
});

test('sonrakiTekrarMetni: tarihli ve tarihsiz', () => {
  assert.equal(sonrakiTekrarMetni('2027-06-30'), 'Tekrar tamamlandı. Bir sonraki tekrar: 30.06.2027');
  assert.equal(sonrakiTekrarMetni(null), 'Tekrar tamamlandı.');
  assert.equal(sonrakiTekrarMetni(undefined), 'Tekrar tamamlandı.');
  assert.equal(sonrakiTekrarMetni('bozuk'), 'Tekrar tamamlandı.');
});

test('trTarih: düz tarih aynen çevrilir; zaman damgası Europe/Nicosia gününe göre', () => {
  assert.equal(trTarih('2027-06-30'), '30.06.2027');
  assert.equal(trTarih('2027-06-30T22:30:00Z'), '01.07.2027'); // yaz saati +03:00: gece yarısını geçti
  assert.equal(trTarih('2027-01-15T21:30:00Z'), '15.01.2027'); // kış saati +02:00: 23:30, aynı gün
  assert.equal(trTarih('2027-01-15T22:30:00Z'), '16.01.2027'); // 00:30 ertesi gün
  assert.equal(trTarih('2027-06-30T22:30:00.123456+00:00'), '01.07.2027'); // Postgres mikrosaniyeli biçimi
});

test('trTarih: boş veya bozuk girdi boş metin', () => {
  for (const d of [null, undefined, '', 'bozuk', '2027-13-45', 5, {}, '30.06.2027']) assert.equal(trTarih(d), '', String(d));
});

test('raporKisiSatiri: yönetici raporundaki kişi satırı', () => {
  const k = raporKisiSatiri({ profile_id: 'p1', ad: 'Ayşe Demir', durum: 'doldu', vade: '2027-01-10', kalan: -5, son_tamamlanma: '2026-01-10', isaret_notu: null, devam: true });
  assert.equal(k.ad, 'Ayşe Demir');
  assert.equal(k.durum.anahtar, 'doldu');
  assert.equal(k.vade, '5 gün geçti');
  assert.equal(k.tarih, '10.01.2027');
  assert.equal(k.not, '');
  assert.equal(k.devam, true);
});

test('raporKisiSatiri: okunmalı kişide not gelir; adı olmayan ve bozuk girdi çökmez', () => {
  const k = raporKisiSatiri({ ad: 'Can', durum: 'okunmali', vade: '2027-01-03', kalan: 2, isaret_notu: 'Form değişti', devam: false });
  assert.equal(k.not, 'Form değişti');
  assert.equal(k.devam, false);
  assert.equal(raporKisiSatiri({ durum: 'doldu' }).ad, '—');
  for (const o of [null, undefined, 5, {}]) {
    const r = raporKisiSatiri(o);
    assert.equal(r.ad, '—');
    assert.equal(r.durum.anahtar, 'guncel');
    assert.equal(r.vade, '');
    assert.equal(r.devam, false);
  }
});

test('isaretSatiri: etkin ve geri alınmış işaret; ad sözlüğünde yoksa —', () => {
  const adlar = { u1: 'Yönetici Bir' };
  const etkin = isaretSatiri({ id: 'm1', marked_at: '2027-06-30T22:30:00Z', marked_by: 'u1', note: 'Check-in adımı değişti', due_on: '2027-07-10', cancelled_at: null, cancelled_by: null }, adlar);
  assert.deepEqual(etkin, { tarih: '01.07.2027', not: 'Check-in adımı değişti', kim: 'Yönetici Bir', durum: 'Etkin' });
  const iptal = isaretSatiri({ id: 'm2', marked_at: '2027-01-15T10:00:00Z', marked_by: 'bilinmeyen', note: 'Eski', due_on: '2027-01-25', cancelled_at: '2027-01-16T10:00:00Z', cancelled_by: 'u1' }, adlar);
  assert.equal(iptal.durum, 'Geri alındı');
  assert.equal(iptal.kim, '—');
  assert.equal(iptal.tarih, '15.01.2027');
  assert.equal(isaretSatiri({ note: 'x' }).kim, '—');
  assert.equal(isaretSatiri({ marked_by: 'u1', note: 'x' }, null).kim, '—');
  for (const o of [null, undefined, 5]) assert.deepEqual(isaretSatiri(o, adlar), { tarih: '', not: '', kim: '—', durum: 'Etkin' });
});
