// Çalıştırma: cd onburo && node --test test/wiki-draft.test.mjs
// Taslak akışı (lib/wiki/draft.js): istemci dışarıdan verilir; burada sahte istemci kullanılır.
import test from 'node:test';
import assert from 'node:assert/strict';
import { fakeDb, kisa } from './helpers/fake-db.mjs';
import { startNewDraft, startEditDraft } from '../lib/wiki/draft.js';

const BLOKLAR = [{ type: 'text', text: 'a' }];
const ekleme = (db) => db.calls.filter((c) => c.steps.some((s) => s.method === 'insert'));

/* ---------- startNewDraft ---------- */

test('startNewDraft: boş taslak ekler ve yeni id\'yi döner', async () => {
  const db = fakeDb([{ data: { id: 'd1' }, error: null }]);
  const id = await startNewDraft({ db, category: 'otel' });
  assert.equal(id, 'd1');
  assert.equal(db.calls.length, 1);
  assert.equal(db.calls[0].name, 'wiki_drafts');
  assert.deepEqual(kisa(db.calls[0])[0], ['insert', { category: 'otel', title: '', blocks: [] }]);
});

test('startNewDraft: kategori verilmezse prosedur', async () => {
  const db = fakeDb([{ data: { id: 'd1' }, error: null }]);
  await startNewDraft({ db });
  assert.equal(kisa(db.calls[0])[0][1].category, 'prosedur');
});

test('startNewDraft: istemci hatası fırlatılır', async () => {
  const db = fakeDb([{ data: null, error: { message: 'boom' } }]);
  await assert.rejects(startNewDraft({ db }), { message: 'boom' });
});

/* ---------- startEditDraft ---------- */

test('startEditDraft: sayfanın taslağı zaten varsa yeni satır eklemez, onun id\'sini döner', async () => {
  const db = fakeDb([{ data: { id: 'd9' }, error: null }]);
  assert.equal(await startEditDraft({ db, pageId: 'p1' }), 'd9');
  assert.equal(db.calls.length, 1);
  assert.equal(ekleme(db).length, 0);
  assert.equal(db.calls[0].name, 'wiki_drafts');
});

test('startEditDraft: taslak yoksa sayfanın kategori, başlık ve bloklarını kopyalayarak ekler (source göndermez)', async () => {
  const db = fakeDb([
    { data: null, error: null },
    { data: { id: 'p1', category: 'otel', title: 'T', blocks: BLOKLAR, archived_at: null }, error: null },
    { data: { id: 'd2' }, error: null },
  ]);
  assert.equal(await startEditDraft({ db, pageId: 'p1' }), 'd2');
  const [e] = ekleme(db);
  assert.equal(e.name, 'wiki_drafts');
  assert.deepEqual(kisa(e)[0], ['insert', { page_id: 'p1', category: 'otel', title: 'T', blocks: BLOKLAR }]);
  assert.equal('source' in kisa(e)[0][1], false);
});

test('startEditDraft: ekleme 23505 (benzersizlik) ile reddedilirse mevcut taslağı yeniden seçip onun id\'sini döner', async () => {
  const db = fakeDb([
    { data: null, error: null },
    { data: { id: 'p1', category: 'otel', title: 'T', blocks: BLOKLAR, archived_at: null }, error: null },
    { data: null, error: { code: '23505', message: 'duplicate key' } },
    { data: { id: 'd3' }, error: null },
  ]);
  assert.equal(await startEditDraft({ db, pageId: 'p1' }), 'd3');
  assert.equal(db.calls.length, 4);
  assert.equal(db.calls[3].name, 'wiki_drafts');
  assert.equal(ekleme(db).length, 1);
});

test('startEditDraft: 23505 sonrası taslak yine bulunamazsa hata fırlatır', async () => {
  const db = fakeDb([
    { data: null, error: null },
    { data: { id: 'p1', category: 'otel', title: 'T', blocks: BLOKLAR, archived_at: null }, error: null },
    { data: null, error: { code: '23505', message: 'duplicate key' } },
    { data: null, error: null },
  ]);
  await assert.rejects(startEditDraft({ db, pageId: 'p1' }));
});

test('startEditDraft: sayfa yoksa hata fırlatır, hiçbir şey eklenmez', async () => {
  const db = fakeDb([{ data: null, error: null }, { data: null, error: null }]);
  await assert.rejects(startEditDraft({ db, pageId: 'p1' }), /bulunamadı/);
  assert.equal(ekleme(db).length, 0);
});

test('startEditDraft: arşivli sayfa için hata fırlatır, hiçbir şey eklenmez', async () => {
  const db = fakeDb([
    { data: null, error: null },
    { data: { id: 'p1', category: 'otel', title: 'T', blocks: BLOKLAR, archived_at: '2026-01-01T00:00:00Z' }, error: null },
  ]);
  await assert.rejects(startEditDraft({ db, pageId: 'p1' }), /arşiv/i);
  assert.equal(ekleme(db).length, 0);
});

test('startEditDraft: sorgu hatası ve başka ekleme hatası fırlatılır', async () => {
  await assert.rejects(startEditDraft({ db: fakeDb([{ data: null, error: { message: 'ağ' } }]), pageId: 'p1' }), { message: 'ağ' });
  const db = fakeDb([
    { data: null, error: null },
    { data: { id: 'p1', category: 'otel', title: 'T', blocks: BLOKLAR, archived_at: null }, error: null },
    { data: null, error: { code: '42501', message: 'yetki' } },
  ]);
  await assert.rejects(startEditDraft({ db, pageId: 'p1' }), { message: 'yetki' });
});
