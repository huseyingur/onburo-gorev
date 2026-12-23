import test from 'node:test';
import assert from 'node:assert/strict';
import { parsePms } from '../lib/checkin/pms.js';

// readWorkbook() çıktısı biçimi: { cells: Map('satır:sütun' -> değer) }, hem satır hem sütun 1'den başlar
const sheetOf = (headers, rows) => {
  const cells = new Map();
  headers.forEach((h, i) => cells.set(`1:${i + 1}`, h));
  rows.forEach((r, ri) => r.forEach((v, i) => { if (v !== null && v !== undefined) cells.set(`${ri + 2}:${i + 1}`, v); }));
  return [{ name: 'S', cells }];
};

const HEAD = ['Oda No', 'Misafir Adı', 'Market', 'TC Kimlik No', 'Pasaport No', 'Kontak Telefonu', 'Rez Id'];

test('PMS okuyucu Market, TC, Pasaport, Rez Id sütunlarını okur', () => {
  const { rows } = parsePms(sheetOf(HEAD, [['715', 'TEST KISI', 'AGENCY', '***0X***', null, '***0X***', 97081321.0]]), { required: ['room', 'guests'] });
  assert.equal(rows[0].market, 'AGENCY');
  assert.equal(rows[0].tc, '***0X***');
  assert.equal(rows[0].passport, '');
  assert.equal(rows[0].phone, '***0X***');
  assert.equal(rows[0].rez_id, '97081321');
});

test('listede TC / Pasaport / Market sütunu yoksa alanlar undefined (boş değil)', () => {
  const { rows } = parsePms(sheetOf(['Oda No', 'Misafir Adı'], [['715', 'TEST KISI']]), { required: ['room', 'guests'] });
  assert.equal(rows[0].tc, undefined);
  assert.equal(rows[0].passport, undefined);
  assert.equal(rows[0].market, undefined);
});

import { isBlank, keyRows, findMissing, verifyCompleted } from '../lib/eksik/eksik.js';

// Sentetik satırlar (gerçek misafir verisi yok). Alanlar parsePms çıktısıyla aynı.
const R = (o = {}) => ({ room_no: '101', guests: 'ALI VELI', agency: 'ACENTA', market: 'AGENCY', tc: '***0X***', passport: '', phone: '***0X***', rez_id: '1', arrival: '2026-12-21', ...o });

test('isBlank: boş, yalnız boşluk ve "-" boştur; maskeli değer doludur', () => {
  assert.equal(isBlank(''), true);
  assert.equal(isBlank('  '), true);
  assert.equal(isBlank('-'), true);
  assert.equal(isBlank(undefined), true);
  assert.equal(isBlank('***0X***'), false);
});

test('eksik kimlik yalnızca TC ve Pasaport ikisi de boşsa; pasaport doluysa eksik değil', () => {
  const { items } = findMissing([R({ tc: '', passport: '' }), R({ guests: 'B C', tc: '', passport: 'U123' }), R({ guests: 'D E' })], []);
  assert.deepEqual(items.map(i => [i.guest, i.eksik]), [['ALI VELI', ['kimlik']]]);
});

test('eksik telefon ve kimlik birlikte tek satırda', () => {
  const { items } = findMissing([R({ tc: '', phone: '' })], []);
  assert.deepEqual(items[0].eksik, ['kimlik', 'telefon']);
});

test('market elemesi büyük/küçük harf ve boşluktan bağımsız; boş market kontrol edilir', () => {
  const rows = [R({ market: ' mice ', tc: '' }), R({ guests: 'X', market: 'CASINO', tc: '' }), R({ guests: 'Y', market: '', tc: '' }), R({ guests: 'Z', market: 'AGENCY', tc: '' })];
  const { items, checked, excluded } = findMissing(rows, ['MICE', 'casino']);
  assert.deepEqual(items.map(i => i.guest), ['Y', 'Z']);
  assert.deepEqual(excluded, { MICE: 1, CASINO: 1 });
  assert.deepEqual(checked, { '': 1, AGENCY: 1 });
});

test('sütun yoksa açık hata: kimlik ve telefon', () => {
  assert.throws(() => findMissing([R({ tc: undefined, passport: undefined })], []), /TC Kimlik \/ Pasaport sütunu yok/);
  assert.throws(() => findMissing([R({ phone: undefined })], []), /Kontak Telefonu sütunu yok/);
});

test('aynı rezervasyonda aynı isim iki kez: anahtarlar benzersiz ve tekrar yüklemede aynı', () => {
  const rows = [R(), R(), R({ guests: 'BASKA' })];
  const a = keyRows(rows).map(x => x.key);
  assert.equal(new Set(a).size, 3);
  assert.deepEqual(keyRows(rows).map(x => x.key), a);
});

test('verifyCompleted: dolu / hala_eksik / bulunamadi; tamamlandi olmayanlar atlanır', () => {
  const before = [R({ guests: 'A1', tc: '', phone: '' }), R({ guests: 'B2', tc: '' }), R({ guests: 'C3', tc: '' }), R({ guests: 'D4', tc: '' })];
  const { items } = findMissing(before, []);
  const key = n => items.find(i => i.guest === n).key;
  const entries = [{ satir_key: key('A1'), tamamlandi: true }, { satir_key: key('B2'), tamamlandi: true }, { satir_key: key('C3'), tamamlandi: true }, { satir_key: key('D4'), tamamlandi: false }];
  const fresh = [R({ guests: 'A1', tc: '', phone: '+90 5xx' }), R({ guests: 'B2', tc: '***0X***' })]; // A1 telefonu doldu, kimlik hâlâ boş; B2 doldu; C3 listede yok
  const out = verifyCompleted(items, entries, fresh);
  assert.deepEqual(out.map(o => [o.key === key('A1') ? 'A1' : o.key === key('B2') ? 'B2' : 'C3', o.sonuc, o.eksik]),
    [['A1', 'hala_eksik', ['kimlik']], ['B2', 'dolu', []], ['C3', 'bulunamadi', []]]);
});

import { eksikReport } from '../lib/eksik/report.js';

test('eksikReport: özet sayıları, bölümler ve dosya adı', () => {
  const { items } = findMissing([R({ guests: 'A1', tc: '' }), R({ guests: 'B2', tc: '' }), R({ guests: 'C3', tc: '' }), R({ guests: 'D4', tc: '' })], []);
  const k = n => items.find(i => i.guest === n).key;
  const entries = [
    { satir_key: k('A1'), tamamlandi: true, neden: 'misafir getirmedi', updated_by: 'u1', updated_at: '2026-12-21T10:00:00Z' },
    { satir_key: k('B2'), tamamlandi: true, neden: '', updated_by: 'u1', updated_at: '2026-12-21T10:05:00Z' },
    { satir_key: k('C3'), tamamlandi: false, neden: 'pasaport yok', updated_by: 'u2', updated_at: '2026-12-21T10:10:00Z' }
  ];
  const guncel = [{ key: k('A1'), sonuc: 'dolu', eksik: [] }, { key: k('B2'), sonuc: 'hala_eksik', eksik: ['kimlik'] }];
  const sess = { kontrol_tarihi: '2026-12-21', status: 'bekliyor', created_by: 'u1', submitted_by: 'u1', submitted_at: '2026-12-21T11:00:00Z', guncel, durum_notu: '' };
  const m = eksikReport({ sess, items, entries, nameOf: id => ({ u1: 'Ayşe', u2: 'Mehmet' }[id] || '—'), now: '2026-12-21T11:30:00Z' });
  assert.equal(m.fileName, 'eksik-bilgi-kontrol-2026-12-21.pdf');
  assert.deepEqual(Object.fromEntries(m.summary), { 'Kontrol edilen kişi': 4, 'Tamamlandı': 2, 'Doğrulandı': 1, 'Doğrulanamadı': 1, 'Tamamlanmadı': 2 });
  const sec = Object.fromEntries(m.sections.map(s => [s.title, s.rows.length]));
  assert.deepEqual(sec, { 'Doğrulanamadı': 1, 'Tamamlanmadı': 2, 'Tamamlananlar': 1 });
  assert.equal(Object.fromEntries(m.meta)['Onaylayan'], '—');
  assert.match(Object.fromEntries(m.meta)['Kontrolü yapan'], /Ayşe/);
});

test('eksikReport: güncel rapor yoksa (tamamlandı kaydı yok) doğrulama sıfır, hata vermez', () => {
  const { items } = findMissing([R({ tc: '' })], []);
  const m = eksikReport({ sess: { kontrol_tarihi: '2026-12-21', status: 'acik', created_by: 'u1', guncel: null }, items, entries: [], nameOf: () => '—' });
  assert.equal(Object.fromEntries(m.summary)['Tamamlanmadı'], 1);
  assert.equal(Object.fromEntries(m.summary)['Doğrulanamadı'], 0);
});

test('TC var ama Pasaport sütunu yoksa (ya da tersi) açık hata; yabancılar sessizce "kimlik eksik" sayılmaz', () => {
  assert.throws(() => findMissing([R({ passport: undefined })], []), /TC Kimlik \/ Pasaport sütunu yok/);
  assert.throws(() => findMissing([R({ tc: undefined })], []), /TC Kimlik \/ Pasaport sütunu yok/);
});

test('Market sütunu yokken market elemesi isteniyorsa açık hata; eleme listesi boşsa sorun yok', () => {
  assert.throws(() => findMissing([R({ market: undefined, tc: '' })], ['MICE']), /Market sütunu yok/);
  assert.equal(findMissing([R({ market: undefined, tc: '' })], []).items.length, 1);
});

test('eksikReport: güncel rapor yüklenmişken sonucu olmayan Tamamlandı kaydı Doğrulanamadı sayılır', () => {
  const { items } = findMissing([R({ guests: 'A1', tc: '' }), R({ guests: 'B2', tc: '' })], []);
  const k = n => items.find(i => i.guest === n).key;
  const entries = [{ satir_key: k('A1'), tamamlandi: true, neden: '', updated_by: 'u1', updated_at: '2026-12-21T10:00:00Z' }, { satir_key: k('B2'), tamamlandi: true, neden: '', updated_by: 'u1', updated_at: '2026-12-21T10:01:00Z' }];
  const sess = { kontrol_tarihi: '2026-12-21', status: 'bekliyor', created_by: 'u1', guncel: [{ key: k('A1'), sonuc: 'dolu', eksik: [] }] }; // B2 için sonuç yok
  const sum = Object.fromEntries(eksikReport({ sess, items, entries, nameOf: () => 'x' }).summary);
  assert.equal(sum['Tamamlandı'], 2);
  assert.equal(sum['Doğrulandı'], 1);
  assert.equal(sum['Doğrulanamadı'], 1);
});
