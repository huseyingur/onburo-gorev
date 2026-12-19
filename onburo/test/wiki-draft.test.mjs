// Çalıştırma: cd onburo && node --test test/wiki-draft.test.mjs
// Taslak akışı (lib/wiki/draft.js): istemci dışarıdan verilir; burada sahte istemci kullanılır.
import test from 'node:test';
import assert from 'node:assert/strict';
import { fakeDb, kisa } from './helpers/fake-db.mjs';
import { startNewDraft, startEditDraft, saveDraft, publishDraft } from '../lib/wiki/draft.js';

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

/* ---------- saveDraft ---------- */

const ALANLAR = { category: 'otel', title: 'Başlık', blocks: [{ type: 'text', text: '  merhaba  ' }, { type: 'text', text: '   ' }] };

test('saveDraft: geçersiz blokta hiç istek atmaz, kind invalid döner', async () => {
  const db = fakeDb([]);
  const s = await saveDraft({ db, id: 'd1', fields: { ...ALANLAR, blocks: [{ type: 'video', url: 'http://x.com' }] }, expectedUpdatedAt: 't0' });
  assert.equal(s.ok, false);
  assert.equal(s.kind, 'invalid');
  assert.match(s.error, /1\. blok/);
  assert.equal(db.calls.length, 0);
});

test('saveDraft: 120 karakterden uzun başlıkta hiç istek atmaz, kind invalid döner', async () => {
  const db = fakeDb([]);
  const s = await saveDraft({ db, id: 'd1', fields: { ...ALANLAR, title: 'a'.repeat(121) }, expectedUpdatedAt: 't0' });
  assert.deepEqual([s.ok, s.kind], [false, 'invalid']);
  assert.equal(db.calls.length, 0);
});

test('saveDraft: tam 120 karakterlik başlık (kod noktasıyla sayılır) kabul edilir', async () => {
  const db = fakeDb([{ data: [{ id: 'd1', updated_at: 't1' }], error: null }]);
  const s = await saveDraft({ db, id: 'd1', fields: { ...ALANLAR, title: '😀'.repeat(120) }, expectedUpdatedAt: 't0' });
  assert.equal(s.ok, true);
});

test('saveDraft: temizlenmiş blokları id ve updated_at koşuluyla gönderir, yeni damgayı metin olarak döner', async () => {
  const db = fakeDb([{ data: [{ id: 'd1', updated_at: '2026-12-18T10:00:00.123456+00:00' }], error: null }]);
  const s = await saveDraft({ db, id: 'd1', fields: ALANLAR, expectedUpdatedAt: '2026-12-18T09:00:00.654321+00:00' });
  assert.deepEqual(s, { ok: true, updatedAt: '2026-12-18T10:00:00.123456+00:00' });
  assert.equal(db.calls.length, 1);
  assert.equal(db.calls[0].name, 'wiki_drafts');
  assert.deepEqual(kisa(db.calls[0]), [
    ['update', { category: 'otel', title: 'Başlık', blocks: [{ type: 'text', text: 'merhaba' }] }],
    ['eq', 'id', 'd1'],
    ['eq', 'updated_at', '2026-12-18T09:00:00.654321+00:00'],
    ['select', 'id, updated_at'],
  ]);
});

test('saveDraft: 0 satır dönerse conflict', async () => {
  const db = fakeDb([{ data: [], error: null }]);
  const s = await saveDraft({ db, id: 'd1', fields: ALANLAR, expectedUpdatedAt: 't0' });
  assert.deepEqual([s.ok, s.kind], [false, 'conflict']);
});

test('saveDraft: istemci hatası kind error ve hatayı döner', async () => {
  const hata = { message: 'ağ koptu' };
  const db = fakeDb([{ data: null, error: hata }]);
  const s = await saveDraft({ db, id: 'd1', fields: ALANLAR, expectedUpdatedAt: 't0' });
  assert.deepEqual([s.ok, s.kind, s.error], [false, 'error', hata]);
});

/* ---------- publishDraft ---------- */

test('publishDraft: wiki_publish rpc\'sini taslak id ve beklenen damgayla çağırır, sayfa id\'sini döner', async () => {
  const db = fakeDb([{ data: 'p1', error: null }]);
  const s = await publishDraft({ db, id: 'd1', expectedUpdatedAt: 't1' });
  assert.deepEqual(s, { ok: true, pageId: 'p1' });
  assert.equal(db.calls.length, 1);
  assert.deepEqual([db.calls[0].kind, db.calls[0].name], ['rpc', 'wiki_publish']);
  assert.deepEqual(db.calls[0].args, { p_draft: 'd1', p_expected_updated_at: 't1' });
});

test('publishDraft: hatada { ok:false, error } döner', async () => {
  const hata = { message: 'Taslak değişmiş' };
  const db = fakeDb([{ data: null, error: hata }]);
  assert.deepEqual(await publishDraft({ db, id: 'd1', expectedUpdatedAt: 't1' }), { ok: false, error: hata });
});
