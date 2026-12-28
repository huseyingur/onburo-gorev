import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ilerlemeler, voucherSatirlari } from '../lib/kontrol/oku.js';

// Supabase sorgu zincirinin sahtesi: filtreler yok sayılır, tablonun satırları döner
const sahte = tablolar => ({
  from: t => {
    const q = { select: () => q, eq: () => q, in: () => q, order: () => q, range: async () => tablolar[t] instanceof Error ? { data: null, error: tablolar[t] } : { data: tablolar[t] || [], error: null } };
    return q;
  }
});

test('eski açık eksik bilgi kontrolünün ilerlemesi okunur', async () => {
  const db = sahte({ eb_sessions: [{ id: 's1', items: [{ key: 'a' }, { key: 'b' }], guncel: null }], eb_entries: [{ id: 'e1', session_id: 's1', satir_key: 'a', tamamlandi: true }] });
  const il = await ilerlemeler(db, 'eksik', ['s1']);
  assert.equal(il.s1.tamam, 1);
  assert.equal(il.s1.toplam, 2);
});

test('kayıt belgesi ve voucher ilerlemesi okunur', async () => {
  const kayit = await ilerlemeler(sahte({ kb_sessions: [{ id: 'k1', pms: [{ room_no: '101', guests: 'ALI' }] }] }), 'kayit', ['k1']);
  assert.equal(kayit.k1.toplam, 1);
  const v = await ilerlemeler(sahte({ checkin_report_rows: [{ id: 'r1', report_id: 'v1', durum: 'ok' }, { id: 'r2', report_id: 'v1', durum: 'err' }] }), 'voucher', ['v1']);
  assert.deepEqual([v.v1.tamam, v.v1.toplam], [1, 2]);
});

test('voucher satırları dizi olarak gelir, hata fırlatılır', async () => {
  assert.deepEqual(await voucherSatirlari(sahte({ checkin_report_rows: [{ id: 'r1' }] }), 'v1'), [{ id: 'r1' }]);
  await assert.rejects(voucherSatirlari(sahte({ checkin_report_rows: new Error('yetki') }), 'v1'), /yetki/);
});
