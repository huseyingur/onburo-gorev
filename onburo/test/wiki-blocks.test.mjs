// Çalıştırma: cd onburo && node --test test/wiki-blocks.test.mjs
// Bilgi Merkezi: kategoriler ve blok yardımcıları. Doğrulama kuralları SQL'deki wiki_valid_blocks ile aynı olmalı;
// ikisi test/fixtures/wiki-blocks.json örnekleriyle birlikte sınanır (SQL tarafı: test/sql/run.sh).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import {
  WIKI_CATEGORIES, categoryLabel, categoryIndex,
} from '../lib/wiki/categories.js';
import {
  BLOCK_TYPES, BLOCK_LIMITS, IMAGE_PATH_RE, VIDEO_URL_RE,
  validateBlocks, cleanBlocks, newBlock, safeVideoUrl, blockText, pageText,
  imagePaths, moveItem, visiblePages,
} from '../lib/wiki/blocks.js';

const UUID = '0b3c9a52-7d1e-4f60-8a2b-5c4d3e2f1a09';
const ornekler = JSON.parse(readFileSync(new URL('./fixtures/wiki-blocks.json', import.meta.url), 'utf8'));

/* ---------- Kategoriler ---------- */

test('kategori anahtarları SQL migration\'daki check listesiyle aynı sırada', () => {
  const sql = readFileSync(new URL('../supabase/migration_v65.sql', import.meta.url), 'utf8');
  const m = sql.match(/category text not null check \(category in \(([^)]*)\)\)/);
  assert.ok(m, 'migration\'da kategori check satırı bulunamadı');
  const sqlKeys = [...m[1].matchAll(/'([a-z]+)'/g)].map((x) => x[1]);
  assert.deepEqual(WIKI_CATEGORIES.map((k) => k.key), sqlKeys);
});

test('altı kategori: acil önce, her birinin liste adı ve tekil adı dolu', () => {
  assert.equal(WIKI_CATEGORIES.length, 6);
  assert.equal(WIKI_CATEGORIES[0].key, 'acil');
  for (const k of WIKI_CATEGORIES) {
    assert.ok(k.label && k.one, `${k.key}: label ve one dolu olmalı`);
  }
});

test('categoryLabel: bilinen anahtarın tekil adı, bilinmeyende anahtarın kendisi', () => {
  assert.equal(categoryLabel('acil'), 'Acil durum');
  assert.equal(categoryLabel('prosedur'), 'Prosedür');
  assert.equal(categoryLabel('yok-boyle-bir'), 'yok-boyle-bir');
  assert.equal(categoryLabel('constructor'), 'constructor'); // Object.prototype anahtarı kategori sayılmaz
  assert.equal(categoryLabel(undefined), '');
});

test('categoryIndex: kategori sırası; bilinmeyen en sonda', () => {
  assert.equal(categoryIndex('acil'), 0);
  assert.equal(categoryIndex('kalici'), 5);
  assert.ok(categoryIndex('yok') > categoryIndex('kalici'));
});

/* ---------- Sınırlar ve düzenli ifadeler ---------- */

test('sınırlar SQL ile aynı', () => {
  assert.deepEqual(BLOCK_TYPES, ['text', 'heading', 'steps', 'warning', 'image', 'video']);
  assert.deepEqual(BLOCK_LIMITS, {
    blocks: 100, text: 5000, heading: 120, steps: 30, stepItem: 500, caption: 200, url: 500,
  });
});

test('düzenli ifadelerde g/y bayrağı yok (test() çağrıları birbirini etkilemez)', () => {
  for (const re of [IMAGE_PATH_RE, VIDEO_URL_RE]) {
    assert.equal(re.global, false);
    assert.equal(re.sticky, false);
  }
  assert.equal(safeVideoUrl('https://youtu.be/x'), 'https://youtu.be/x');
  assert.equal(safeVideoUrl('https://youtu.be/x'), 'https://youtu.be/x');
});

/* ---------- validateBlocks: ortak örnek listesi ---------- */

test('ortak örnek listesi dolu', () => {
  assert.ok(ornekler.length >= 70);
});

for (const o of ornekler) {
  test(`validateBlocks: ${o.ad}`, () => {
    const r = validateBlocks(o.blocks);
    assert.equal(r.ok, o.ok, JSON.stringify(r));
    if (!o.ok) assert.ok(typeof r.error === 'string' && r.error.length > 0, 'hata metni boş');
  });
}

test('validateBlocks: Object.prototype adlı türler geçersiz', () => {
  for (const type of ['constructor', '__proto__', 'toString', 'hasOwnProperty']) {
    assert.equal(validateBlocks([{ type, text: 'a' }]).ok, false, type);
  }
});

test('validateBlocks: hata hangi bloğun hatalı olduğunu söyler', () => {
  const r = validateBlocks([{ type: 'text', text: 'a' }, { type: 'video', url: 'javascript:alert(1)' }]);
  assert.equal(r.ok, false);
  assert.match(r.error, /^2\. blok/);
  assert.match(r.error, /https:\/\//);
});

test('validateBlocks: girdiyi değiştirmez', () => {
  const b = [{ type: 'steps', items: ['a', 'b'] }];
  const kopya = JSON.parse(JSON.stringify(b));
  validateBlocks(b);
  assert.deepEqual(b, kopya);
});

/* ---------- cleanBlocks ---------- */

test('cleanBlocks: boşları atar, metni kırpar', () => {
  const sonuc = cleanBlocks([
    { type: 'text', text: '  ' },
    { type: 'text', text: ' a ' },
    { type: 'steps', items: ['', ' x '] },
    { type: 'image', path: '' },
  ]);
  assert.deepEqual(sonuc, [{ type: 'text', text: 'a' }, { type: 'steps', items: ['x'] }]);
});

test('cleanBlocks: adımı kalmayan steps, boş başlık ve boş video atılır', () => {
  assert.deepEqual(cleanBlocks([
    { type: 'steps', items: ['', '  '] },
    { type: 'heading', text: ' ' },
    { type: 'warning', text: '' },
    { type: 'video', url: '  ' },
  ]), []);
});

test('cleanBlocks: görsel ve video kırpılır, bilinmeyen anahtarlar düşer, bilinmeyen/bozuk bloklar atılır', () => {
  const sonuc = cleanBlocks([
    { type: 'image', path: ` ${UUID}.jpg `, caption: ' Resepsiyon ', fazla: 1 },
    { type: 'image', path: `${UUID}.jpg` },
    { type: 'video', url: ' https://youtu.be/x ' },
    { type: 'script', text: 'x' },
    null,
    'x',
    [],
  ]);
  assert.deepEqual(sonuc, [
    { type: 'image', path: `${UUID}.jpg`, caption: 'Resepsiyon' },
    { type: 'image', path: `${UUID}.jpg` },
    { type: 'video', url: 'https://youtu.be/x' },
  ]);
});

test('cleanBlocks: girdiyi değiştirmez, dizi değilse boş dizi verir', () => {
  const b = [{ type: 'text', text: ' a ' }, { type: 'steps', items: [' x ', ''] }];
  const kopya = JSON.parse(JSON.stringify(b));
  const sonuc = cleanBlocks(b);
  assert.deepEqual(b, kopya);
  assert.notEqual(sonuc[1].items, b[1].items);
  assert.deepEqual(cleanBlocks(null), []);
  assert.deepEqual(cleanBlocks({}), []);
});

/* ---------- newBlock ---------- */

test('newBlock: her tür için boş blok', () => {
  assert.deepEqual(newBlock('text'), { type: 'text', text: '' });
  assert.deepEqual(newBlock('heading'), { type: 'heading', text: '' });
  assert.deepEqual(newBlock('warning'), { type: 'warning', text: '' });
  assert.deepEqual(newBlock('steps'), { type: 'steps', items: [''] });
  assert.deepEqual(newBlock('image'), { type: 'image', path: '', caption: '' });
  assert.deepEqual(newBlock('video'), { type: 'video', url: '' });
});

test('newBlock: her çağrı yeni nesne döner; bilinmeyen tür hata verir', () => {
  const a = newBlock('steps');
  const b = newBlock('steps');
  assert.notEqual(a, b);
  assert.notEqual(a.items, b.items);
  assert.throws(() => newBlock('script'));
  assert.throws(() => newBlock('constructor'));
});

/* ---------- safeVideoUrl ---------- */

test('safeVideoUrl: güvenli adresi (kırpılmış) verir', () => {
  assert.equal(safeVideoUrl('https://youtu.be/x'), 'https://youtu.be/x');
  assert.equal(safeVideoUrl(' https://youtu.be/x '), 'https://youtu.be/x');
  assert.equal(safeVideoUrl('HTTPS://A.B/x'), 'HTTPS://A.B/x');
  assert.equal(safeVideoUrl('https://www.youtube.com/watch?v=abc123&t=10s'), 'https://www.youtube.com/watch?v=abc123&t=10s');
});

test('safeVideoUrl: güvensiz adresler için null', () => {
  for (const u of [
    'http://x', 'javascript:alert(1)', 'https://u:p@a.b', 'https://u@a.b/x', '', '   ', null, undefined, 5, {},
    'https://a.b/x y', 'https://a.b/ç', 'https://', `https://a.b/${'a'.repeat(500)}`,
  ]) {
    assert.equal(safeVideoUrl(u), null, String(u));
  }
});

/* ---------- blockText / pageText ---------- */

test('blockText: aranabilir düz metin', () => {
  assert.equal(blockText({ type: 'text', text: 'a' }), 'a');
  assert.equal(blockText({ type: 'heading', text: 'H' }), 'H');
  assert.equal(blockText({ type: 'warning', text: 'W' }), 'W');
  assert.equal(blockText({ type: 'steps', items: ['bir', 'iki'] }), 'bir\niki');
  assert.equal(blockText({ type: 'image', path: `${UUID}.jpg`, caption: 'Resepsiyon' }), 'Resepsiyon');
  assert.equal(blockText({ type: 'image', path: `${UUID}.jpg` }), '');
  assert.equal(blockText({ type: 'video', url: 'https://youtu.be/x' }), '');
  assert.equal(blockText(null), '');
  assert.equal(blockText({ type: 'script', text: 'x' }), '');
});

test('pageText: başlık ve boş olmayan blok metinleri, satır sonuyla', () => {
  const sayfa = {
    title: 'Geç çıkış',
    blocks: [
      { type: 'text', text: 'a' },
      { type: 'image', path: `${UUID}.jpg`, caption: '' },
      { type: 'steps', items: ['x', 'y'] },
    ],
  };
  assert.equal(pageText(sayfa), 'Geç çıkış\na\nx\ny');
  assert.equal(pageText({ title: 'T' }), 'T');
  assert.equal(pageText({ blocks: [{ type: 'text', text: 'a' }] }), 'a');
  assert.equal(pageText(null), '');
});

/* ---------- imagePaths ---------- */

test('imagePaths: tekrarsız ve sırayla; boş yollar sayılmaz', () => {
  const baska = '11111111-2222-4333-8444-555555555555';
  assert.deepEqual(imagePaths([
    { type: 'image', path: `${UUID}.jpg` },
    { type: 'text', text: 'a' },
    { type: 'image', path: `${baska}.jpg` },
    { type: 'image', path: `${UUID}.jpg` },
    { type: 'image', path: '' },
  ]), [`${UUID}.jpg`, `${baska}.jpg`]);
  assert.deepEqual(imagePaths(null), []);
});

/* ---------- moveItem ---------- */

test('moveItem: yukarı/aşağı taşır, sınırda aynı sıralı kopya verir, girdiyi değiştirmez', () => {
  const liste = ['a', 'b', 'c'];
  assert.deepEqual(moveItem(liste, 0, -1), ['a', 'b', 'c']);
  assert.deepEqual(moveItem(liste, 0, 1), ['b', 'a', 'c']);
  assert.deepEqual(moveItem(liste, 1, -1), ['b', 'a', 'c']);
  assert.deepEqual(moveItem(liste, 2, 1), ['a', 'b', 'c']);
  assert.deepEqual(moveItem(liste, 2, -1), ['a', 'c', 'b']);
  assert.deepEqual(moveItem(liste, 9, -1), ['a', 'b', 'c']);
  assert.notEqual(moveItem(liste, 0, -1), liste);
  assert.deepEqual(liste, ['a', 'b', 'c']);
});

/* ---------- visiblePages ---------- */

test('visiblePages: yalnızca archived_at === null olanlar; alan eksikse satır çıkar', () => {
  const girdi = [{ id: 1, archived_at: null }, { id: 2, archived_at: '2026-01-01T00:00:00Z' }, { id: 3 }];
  const kopya = JSON.parse(JSON.stringify(girdi));
  assert.deepEqual(visiblePages(girdi), [{ id: 1, archived_at: null }]);
  assert.deepEqual(girdi, kopya);
  assert.deepEqual(visiblePages([{ id: 4, archived_at: undefined }]), []);
  assert.deepEqual(visiblePages(null), []);
});
