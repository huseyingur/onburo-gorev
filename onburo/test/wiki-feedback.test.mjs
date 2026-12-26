// Çalıştırma: cd onburo && node --test test/wiki-feedback.test.mjs
// "Bu bilgi yanlış / anlamadım" bildirimi doğrulaması (lib/wiki/feedback.js). Kurallar wiki_feedback tablosundakiyle aynıdır.
import test from 'node:test';
import assert from 'node:assert/strict';
import { FEEDBACK_KINDS, validateFeedback, feedbackRow } from '../lib/wiki/feedback.js';

test('FEEDBACK_KINDS: iki tür ve ekran adları', () => {
  assert.deepEqual(FEEDBACK_KINDS, { yanlis: 'Yanlış bilgi', anlamadim: 'Anlaşılmadı' });
});

test('geçerli tür ve not olduğu gibi döner', () => {
  assert.deepEqual(validateFeedback({ kind: 'yanlis', note: '2. adım artık farklı.' }), { ok: true, value: { kind: 'yanlis', note: '2. adım artık farklı.' } });
  assert.deepEqual(validateFeedback({ kind: 'anlamadim', note: 'x' }), { ok: true, value: { kind: 'anlamadim', note: 'x' } });
});

test('geçersiz tür reddedilir (bilinmeyen, boş, eksik, Object.prototype adı)', () => {
  for (const kind of ['x', '', undefined, null, 'toString', 'YANLIS', 5]) {
    const s = validateFeedback({ kind, note: '' });
    assert.equal(s.ok, false, String(kind));
    assert.equal(typeof s.error, 'string');
  }
});

test('not zorunlu değildir: boşluklardan oluşan not "" olur, boş ve eksik de "" olur', () => {
  assert.deepEqual(validateFeedback({ kind: 'yanlis', note: '  ' }), { ok: true, value: { kind: 'yanlis', note: '' } });
  assert.deepEqual(validateFeedback({ kind: 'yanlis', note: '' }), { ok: true, value: { kind: 'yanlis', note: '' } });
  assert.deepEqual(validateFeedback({ kind: 'yanlis' }), { ok: true, value: { kind: 'yanlis', note: '' } });
  assert.deepEqual(validateFeedback({ kind: 'yanlis', note: null }), { ok: true, value: { kind: 'yanlis', note: '' } });
});

test('not baştan ve sondan kırpılır', () => {
  assert.deepEqual(validateFeedback({ kind: 'anlamadim', note: ' a ' }).value, { kind: 'anlamadim', note: 'a' });
});

test('not tam 1000 karakter olabilir, 1001 olamaz (kod noktasıyla sayılır)', () => {
  assert.equal(validateFeedback({ kind: 'yanlis', note: 'a'.repeat(1000) }).ok, true);
  assert.equal(validateFeedback({ kind: 'yanlis', note: '😀'.repeat(1000) }).ok, true);
  const s = validateFeedback({ kind: 'yanlis', note: 'a'.repeat(1001) });
  assert.equal(s.ok, false);
  assert.match(s.error, /1000/);
  assert.equal(validateFeedback({ kind: 'yanlis', note: '😀'.repeat(1001) }).ok, false);
});

test('kırpmadan sonra 1000\'i aşmayan not kabul edilir (sondaki boşluklar sayılmaz)', () => {
  assert.equal(validateFeedback({ kind: 'yanlis', note: `${'a'.repeat(1000)}   ` }).ok, true);
});

test('metin olmayan not reddedilir', () => {
  for (const note of [5, {}, [], true]) assert.equal(validateFeedback({ kind: 'yanlis', note }).ok, false, JSON.stringify(note));
});

test('girdi nesne değilse reddedilir', () => {
  for (const g of [undefined, null, 'yanlis', 5]) assert.equal(validateFeedback(g).ok, false);
});

// ===== Bildirim satırı: bir sayfaya YA DA bir derse (wiki_feedback_hedef kuralı: tam biri dolu) =====
const SAYFA = '11111111-0000-4000-8000-000000000001';
const DERS = 'e2000000-0000-4000-8000-000000000021';

test('feedbackRow: sayfa bildirimi yalnızca page_id yazar', () => {
  assert.deepEqual(feedbackRow({ pageId: SAYFA }, { kind: 'yanlis', note: ' x ' }), { ok: true, value: { page_id: SAYFA, kind: 'yanlis', note: 'x' } });
});

test('feedbackRow: ders bildirimi yalnızca subsection_id yazar', () => {
  assert.deepEqual(feedbackRow({ subsectionId: DERS }, { kind: 'anlamadim' }), { ok: true, value: { subsection_id: DERS, kind: 'anlamadim', note: '' } });
});

test('feedbackRow: ikisi birden, ikisi de yok veya boş kimlik reddedilir', () => {
  for (const hedef of [{ pageId: SAYFA, subsectionId: DERS }, {}, { pageId: '' }, { subsectionId: null }, { pageId: 5 }, null, undefined]) {
    const s = feedbackRow(hedef, { kind: 'yanlis', note: '' });
    assert.equal(s.ok, false, JSON.stringify(hedef));
    assert.equal(typeof s.error, 'string');
  }
});

test('feedbackRow: tür ve not kuralları aynen geçerlidir', () => {
  assert.equal(feedbackRow({ pageId: SAYFA }, { kind: 'x', note: '' }).ok, false);
  assert.equal(feedbackRow({ subsectionId: DERS }, { kind: 'yanlis', note: 'a'.repeat(1001) }).ok, false);
});
