import { test } from 'node:test';
import assert from 'node:assert/strict';
import { voucherAcik, voucherIlerleme, kayitIlerleme, eksikIlerleme } from '../lib/kontrol/durum.js';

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
