// Çalıştırma: cd onburo && node --test test/wiki-search.test.mjs
// Bilgi Merkezi: Türkçe harf eşitleme ve arama (saf fonksiyonlar).
import test from 'node:test';
import assert from 'node:assert/strict';
import { fold, foldChars, searchPages } from '../lib/wiki/search.js';

// Deneme sayfası: tek metin bloğu
const sayfa = (id, category, title, text) => ({
  id, category, title, blocks: text ? [{ type: 'text', text }] : [], archived_at: null,
});
const ids = (sonuc) => sonuc.map((r) => r.page.id);

/* ---------- fold / foldChars ---------- */

test('fold: Türkçe büyük/küçük harf ve noktalı/noktasız i eşitlenir', () => {
  assert.equal(fold('İŞÇİ ışık'), 'isci isik');
  assert.equal(fold('IŞIK'), 'isik');
  assert.equal(fold('İŞLEM'), fold('islem'));
});

test('fold: boşlukları teke indirir ve kırpar', () => {
  assert.equal(fold('  Geç   Çıkış '), 'gec cikis');
  assert.equal(fold('a\n\tb'), 'a b');
});

test('foldChars: uzunluğu korur; â î û (ve büyükleri) sadeleşir', () => {
  assert.equal(foldChars('İŞİK').length, 4);
  assert.equal(foldChars('İIıŞşĞğÜüÖöÇç'), 'iiissgguuoocc');
  assert.equal(foldChars('ÂÎÛâîû'), 'aiuaiu');
  assert.equal(fold('Hâlâ'), 'hala');
});

test('fold: ayrışık (birleştirici işaretli) yazım normal yazımla aynı sonucu verir', () => {
  assert.equal(fold('C\u0327ıkıs\u0327'), 'cikis'); // Ç ve ş ayrışık
  assert.equal(fold('S\u0327I\u0307S\u0327'), 'sis'); // Ş, İ, Ş ayrışık
  assert.equal(fold('Çıkış'), 'cikis');
  assert.equal(fold('ş'), 's');
});

test('fold: metin olmayan girdi boş metin', () => {
  assert.equal(fold(undefined), '');
  assert.equal(fold(null), '');
  assert.equal(fold(5), '');
});

/* ---------- searchPages ---------- */

test('"Geç çıkış işlemi" büyük harfli, aksanlı ve aksansız sorguyla bulunur', () => {
  const p = sayfa('1', 'prosedur', 'Geç çıkış işlemi', 'Misafir hesabı kapatılır.');
  for (const q of ['GEC CIKIS', 'geç çıkış', 'cikis', 'İŞLEM', 'islemi']) {
    assert.deepEqual(ids(searchPages([p], q)), ['1'], q);
  }
});

test('metindeki "ışık" büyük harfli ISIK ile bulunur', () => {
  const p = sayfa('1', 'nasil', 'Lobi', 'Akşam ışık seviyesi düşürülür.');
  assert.deepEqual(ids(searchPages([p], 'ISIK')), ['1']);
});

test('metni ayrışık yazılmış sayfa normal yazılmış sorguyla bulunur', () => {
  const p = sayfa('1', 'nasil', 'Kapanış', 'Ge\u00e7 C\u0327ıkıs\u0327 saati 12:00.');
  assert.deepEqual(ids(searchPages([p], 'çıkış')), ['1']);
});

test('tüm kelimeler geçmeli (VE): olmayan kelime sonucu boşaltır', () => {
  const p = sayfa('1', 'prosedur', 'Geç çıkış işlemi', 'Misafir hesabı kapatılır.');
  assert.deepEqual(searchPages([p], 'gec banyo'), []);
  assert.deepEqual(ids(searchPages([p], 'gec hesabi')), ['1']); // biri başlıkta, biri metinde
});

test('başlıkta geçen sayfa yalnız metinde geçenden önce gelir', () => {
  const metinde = sayfa('metin', 'acil', 'Genel bilgi', 'Yangın halinde toplanma alanına gidilir.');
  const baslikta = sayfa('baslik', 'otel', 'Yangın', 'Alarm sesi duyulur.');
  const sonuc = searchPages([metinde, baslikta], 'yangin');
  assert.deepEqual(ids(sonuc), ['baslik', 'metin']);
  assert.ok(sonuc[0].score > sonuc[1].score);
});

test('puan: başlıkta geçen her kelime 3, metinde 1', () => {
  const p = sayfa('1', 'prosedur', 'Geç çıkış', 'Misafir bekler.');
  assert.equal(searchPages([p], 'gec')[0].score, 3);
  assert.equal(searchPages([p], 'misafir')[0].score, 1);
  assert.equal(searchPages([p], 'gec misafir')[0].score, 4);
});

test('eşit puanda önce kategori sırası, sonra başlık', () => {
  const a = sayfa('a', 'otel', 'Zeta', 'ortak kelime');
  const b = sayfa('b', 'acil', 'Zeta', 'ortak kelime');
  const c = sayfa('c', 'otel', 'Alfa', 'ortak kelime');
  assert.deepEqual(ids(searchPages([a, b, c], 'ortak')), ['b', 'c', 'a']);
});

test('snippet eşleşen kelimeyi içerir, en fazla 120 karakterdir ve özgün yazımdan kesilir', () => {
  const uzun = `${'Bu satır dolgudur. '.repeat(40)}Geç çıkış saati ücrete tabidir. ${'Bu da dolgu. '.repeat(40)}`;
  const p = sayfa('1', 'prosedur', 'Kurallar', uzun);
  const [r] = searchPages([p], 'CIKIS');
  assert.ok(r.snippet.length <= 120, `uzunluk ${r.snippet.length}`);
  assert.ok(r.snippet.includes('çıkış'), r.snippet); // özgün (Türkçe harfli) metinden
});

test('snippet baştan yarım kelimeyle başlamaz', () => {
  const metin = `${'abcdefghij '.repeat(30)}hedef ${'abcdefghij '.repeat(30)}`;
  const p = sayfa('1', 'nasil', 'T', metin);
  const [r] = searchPages([p], 'hedef');
  const parcalar = r.snippet.replace(/…/g, '').trim().split(' ');
  assert.ok(parcalar.every((k) => k === 'abcdefghij' || k === 'hedef'), r.snippet);
  assert.ok(r.snippet.startsWith('…'), r.snippet);
  assert.ok(r.snippet.length <= 120);
});

test('snippet başlıkta eşleşen ama metinde olmayan sorguda da kelimeyi içerir', () => {
  const p = sayfa('1', 'acil', 'Yangın', 'Alarm sesi duyulur.');
  const [r] = searchPages([p], 'yangin');
  assert.ok(fold(r.snippet).includes('yangin'), r.snippet);
  assert.ok(r.snippet.length <= 120);
});

test('çok satırlı metinde snippet tek satıra indirilir', () => {
  const p = sayfa('1', 'nasil', 'T', 'birinci satır\nikinci   satır');
  const [r] = searchPages([p], 'ikinci');
  assert.equal(r.snippet.includes('\n'), false);
  assert.ok(r.snippet.includes('ikinci satır'));
});

test('çok kısa veya boş sorgu boş döner', () => {
  const p = sayfa('1', 'prosedur', 'Alarm', 'a b c');
  assert.deepEqual(searchPages([p], 'a'), []);
  assert.deepEqual(searchPages([p], ''), []);
  assert.deepEqual(searchPages([p], '   '), []);
  assert.deepEqual(searchPages([p], undefined), []);
});

test('sonuç biçimi { page, score, snippet }; limit uygulanır; girdi değişmez', () => {
  const sayfalar = Array.from({ length: 25 }, (_, i) => sayfa(`id${i}`, 'nasil', `Sayfa ${String(i).padStart(2, '0')}`, 'anahtar kelime'));
  const kopya = JSON.parse(JSON.stringify(sayfalar));
  const sonuc = searchPages(sayfalar, 'anahtar');
  assert.equal(sonuc.length, 20);
  assert.equal(searchPages(sayfalar, 'anahtar', 5).length, 5);
  assert.equal(sonuc[0].page, sayfalar[0]);
  assert.equal(typeof sonuc[0].score, 'number');
  assert.equal(typeof sonuc[0].snippet, 'string');
  assert.deepEqual(sayfalar, kopya);
});

test('bozuk girdi hata vermez', () => {
  assert.deepEqual(searchPages(null, 'alarm'), []);
  assert.deepEqual(searchPages([null, { id: 'x' }, { id: 'y', title: 'Alarm' }].filter(Boolean), 'alarm').map((r) => r.page.id), ['y']);
});
