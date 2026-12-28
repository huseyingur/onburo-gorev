import { vardiyaSecenekleri, vardiyaListesi } from '../lib/kontrol/vardiya.js';
import { ayniTarihSec } from '../lib/kontrol/katil.js';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { voucherAcik, voucherIlerleme, kayitIlerleme, eksikIlerleme, kartDurumu } from '../lib/kontrol/durum.js';
import { tasiTakip, takipKolonlari } from '../lib/kontrol/yenile.js';

test('voucher satırı: uyuşan tamam; diğerleri yalnız Düzeltildi / Sorun yok ile kapanır', () => {
  assert.equal(voucherAcik({ status: 'ok' }, {}), false);
  assert.equal(voucherAcik({ status: 'err' }), true);
  assert.equal(voucherAcik({ status: 'warn' }, { s: 'bildirildi' }), true);
  assert.equal(voucherAcik({ status: 'err' }, { s: 'duzeltildi' }), false);
  assert.equal(voucherAcik({ status: 'err' }, { s: 'onaylandi' }), false);
});

test('voucher ilerlemesi: notu boş açık satırlar sebepsizdir', () => {
  const rows = [{ id: 0, status: 'ok' }, { id: 1, status: 'err' }, { id: 2, status: 'warn' }, { id: 3, status: 'err' }];
  const r = voucherIlerleme(rows, { 1: { note: '  ' }, 2: { note: 'acenteye yazıldı' }, 3: { s: 'duzeltildi' } });
  assert.equal(r.toplam, 4);
  assert.equal(r.tamam, 2);
  assert.deepEqual(r.acik.map(x => x.id), [1, 2]);
  assert.deepEqual(r.sebepsiz.map(x => x.id), [1]);
});

test('kayıt ilerlemesi: onaysız odalar açık, sebep istenmez', () => {
  const r = kayitIlerleme({ total: 3, confirmed: 1, missing: [{ room_no: '2' }, { room_no: '3' }], openExceptions: [{ id: 'x' }] });
  assert.deepEqual([r.tamam, r.toplam, r.acik.length, r.istisna.length, r.sebepsiz], [1, 3, 2, 1, undefined]);
});

test('eksik ilerlemesi: güncel rapor yokken işaretli tamam; rapor varsa yalnız dolu tamam', () => {
  const items = [{ key: 'a' }, { key: 'b' }, { key: 'c' }];
  const entries = [{ satir_key: 'a', tamamlandi: true, neden: '' }, { satir_key: 'b', tamamlandi: true, neden: '' }, { satir_key: 'c', tamamlandi: false, neden: 'misafir odada yok' }];
  const once = eksikIlerleme(items, entries, null);
  assert.deepEqual([once.tamam, once.sebepsiz.length], [2, 0]);
  const sonra = eksikIlerleme(items, entries, [{ key: 'a', sonuc: 'dolu' }, { key: 'b', sonuc: 'hala_eksik' }]);
  assert.equal(sonra.tamam, 1);
  assert.deepEqual(sonra.acik.map(x => x.key), ['b', 'c']);
  assert.deepEqual(sonra.sebepsiz.map(x => x.key), ['b']);
});

test('dosya yeniden yüklenince oda + voucher eşleşen satır takibini korur; tekrarlar sırayla eşleşir', () => {
  const eski = [{ id: 0, room_no: '101', voucher_no: 'A' }, { id: 1, room_no: '102', voucher_no: 'B' }, { id: 2, room_no: '102', voucher_no: 'B' }];
  const track = { 0: { s: 'duzeltildi', note: 'x' }, 1: { note: 'bir' }, 2: { note: 'iki' } };
  const yeni = [{ id: 0, room_no: '102', voucher_no: 'B' }, { id: 1, room_no: '103', voucher_no: 'C' }, { id: 2, room_no: '102', voucher_no: 'B' }, { id: 3, room_no: '101', voucher_no: 'A' }];
  assert.deepEqual(tasiTakip(eski, track, yeni), { 0: { note: 'bir' }, 2: { note: 'iki' }, 3: { s: 'duzeltildi', note: 'x' } });
});

test('giriş kartı: bugünün iptal olmayan en yeni kaydı ve eski açıklar', () => {
  const k = (id, d, status, created_at) => ({ id, kontrol_tarihi: d, status, created_at });
  const r = kartDurumu([k(1, '2026-12-27', 'bekliyor', '2026-12-27T08'), k(2, '2026-12-27', 'acik', '2026-12-27T10'), k(3, '2026-12-27', 'iptal', '2026-12-27T11'),
    k(4, '2026-12-26', 'geri', '2026-12-26T09'), k(5, '2026-12-25', 'onaylandi', '2026-12-25T09')], '2026-12-27');
  assert.equal(r.bugun.id, 2);
  assert.equal(r.eskiAcik, 1);
  assert.deepEqual(kartDurumu([], '2026-12-27'), { bugun: null, yeni: true, eskiAcik: 0 });
});

test('vardiya seçenekleri: saate göre içinde bulunulan ve önceki iki vardiya', () => {
  const ad = iso => vardiyaSecenekleri(Date.parse(iso)).map(x => `${x.gun} ${x.vardiya}`);
  assert.deepEqual(ad('2026-12-20T07:59:00+02:00'), ['2026-12-19 C', '2026-12-19 B', '2026-12-19 A']);
  assert.deepEqual(ad('2026-12-20T08:00:00+02:00'), ['2026-12-20 A', '2026-12-19 C', '2026-12-19 B']);
  assert.deepEqual(ad('2026-12-20T16:00:00+02:00'), ['2026-12-20 B', '2026-12-20 A', '2026-12-19 C']);
  assert.equal(ad('2026-12-21T00:00:00+02:00')[0], '2026-12-20 C');
  assert.equal(ad('2026-07-01T08:00:00+03:00')[0], '2026-07-01 A'); // yaz saati
});

test('devirden gelen vardiya seçili gelir; listede yoksa eklenir', () => {
  const now = Date.parse('2026-12-20T16:10:00+02:00'); // saat B'yi gösterir
  assert.deepEqual(vardiyaListesi({ gun: '2026-12-20', vardiya: 'A' }, now).secili, { gun: '2026-12-20', vardiya: 'A' });
  assert.equal(vardiyaListesi({ gun: '2026-12-20', vardiya: 'A' }, now).list.length, 3);
  const eski = vardiyaListesi({ gun: '2026-12-18', vardiya: 'B' }, now);
  assert.deepEqual(eski.secili, { gun: '2026-12-18', vardiya: 'B' });
  assert.deepEqual(eski.list[3], eski.secili);
  assert.deepEqual(vardiyaListesi(null, now).secili, { gun: '2026-12-20', vardiya: 'B' });
  assert.deepEqual(vardiyaListesi({ gun: 'x', vardiya: 'Z' }, now).secili, { gun: '2026-12-20', vardiya: 'B' });
});

test('aynı tarihteki kayıt: seçilen vardiyanınki önce gelir ve yalnız o "aynı vardiya" sayılır', () => {
  const v = { gun: '2026-12-20', vardiya: 'B' };
  const a = { id: 1, vardiya_gunu: '2026-12-20', vardiya: 'A' }, b = { id: 2, vardiya_gunu: '2026-12-20', vardiya: 'B' };
  assert.equal(ayniTarihSec([], v), null);
  assert.deepEqual(ayniTarihSec([a], v), { kayit: a, ayniVardiya: false });
  assert.deepEqual(ayniTarihSec([a, b], v), { kayit: b, ayniVardiya: true });
});

test('kart: gönderilmiş kayıt varken yeni kontrol açılabilir, açık / geri varken açılmaz', () => {
  const k = status => kartDurumu([{ id: 1, kontrol_tarihi: '2026-12-20', status, created_at: 'x' }], '2026-12-20').yeni;
  assert.equal(k('bekliyor'), true);
  assert.equal(k('onaylandi'), true);
  assert.equal(k('acik'), false);
  assert.equal(k('geri'), false);
  assert.equal(kartDurumu([], '2026-12-20').yeni, true);
});

test('takip kaydı yalnız değişen sütunu yazar', () => {
  assert.deepEqual(takipKolonlari({ s: '' }), { takip_durumu: null });
  assert.deepEqual(takipKolonlari({ note: 'arandı' }), { note: 'arandı' });
});
