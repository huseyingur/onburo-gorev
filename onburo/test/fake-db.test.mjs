// Çalıştırma: cd onburo && node --test test/fake-db.test.mjs
// Sahte Supabase istemcisinin kendi denemesi (test/helpers/fake-db.mjs): diğer testler ona güvenir.
import test from 'node:test';
import assert from 'node:assert/strict';
import { fakeDb, kisa } from './helpers/fake-db.mjs';

test('from(): zincirlenebilir; await edilince sıradaki yanıtı verir', async () => {
  const db = fakeDb([{ data: [{ id: 1 }], error: null }, { data: { id: 2 }, error: null }]);
  assert.deepEqual(await db.from('t').select('id').eq('a', 1), { data: [{ id: 1 }], error: null });
  assert.deepEqual(await db.from('t').select('id').single(), { data: { id: 2 }, error: null });
});

test('rpc(): sıradaki yanıtı verir', async () => {
  const db = fakeDb([{ data: 'sonuc', error: null }]);
  assert.deepEqual(await db.rpc('islev', { x: 1 }), { data: 'sonuc', error: null });
});

test('calls: tablo/işlev adı ve zincirdeki her yöntem ile argümanları kaydedilir', async () => {
  const db = fakeDb([{ data: null, error: null }, { data: null, error: null }]);
  await db.from('wiki_drafts').update({ title: 'a' }).eq('id', 'x').select('id');
  await db.rpc('wiki_publish', { p_draft: 'x' });
  assert.equal(db.calls.length, 2);
  assert.equal(db.calls[0].kind, 'from');
  assert.equal(db.calls[0].name, 'wiki_drafts');
  assert.deepEqual(kisa(db.calls[0]), [['update', { title: 'a' }], ['eq', 'id', 'x'], ['select', 'id']]);
  assert.equal(db.calls[1].kind, 'rpc');
  assert.equal(db.calls[1].name, 'wiki_publish');
  assert.deepEqual(db.calls[1].args, { p_draft: 'x' });
});

test('yanıt kalmadıysa belirgin bir hata döner (sessizce geçmez)', async () => {
  const db = fakeDb([]);
  const r = await db.from('t').select('id');
  assert.equal(r.data, null);
  assert.match(r.error.message, /yanıt kalmadı/);
});

test('işlev yanıtı çağrı bilgisiyle çağrılır', async () => {
  const db = fakeDb([(call) => ({ data: call.name, error: null })]);
  assert.deepEqual(await db.from('tablo_adi').select('id'), { data: 'tablo_adi', error: null });
});
