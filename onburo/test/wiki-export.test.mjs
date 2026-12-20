// Çalıştırma: cd onburo && node --test test/wiki-export.test.mjs
// ZIP yedek: lib/wiki/zip.js (sıkıştırmasız ZIP yazıcı) ve lib/wiki/export.js (HTML + veri.json üretimi).
import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { crc32, zipStore } from '../lib/wiki/zip.js';
import { MAX_BACKUP_BYTES, escapeHtml, pageToHtml, buildExportFiles } from '../lib/wiki/export.js';

const enc = (s) => new TextEncoder().encode(s);
const dec = (b) => new TextDecoder().decode(b);

/* ---------- crc32 ---------- */

test('crc32: "123456789" için 0xCBF43926, boş girdi için 0, sonuç işaretsiz', () => {
  assert.equal(crc32(enc('123456789')), 0xCBF43926);
  assert.equal(crc32(new Uint8Array(0)), 0);
  assert.ok(crc32(new Uint8Array([255, 255, 255, 255])) >= 0);
  assert.equal(crc32(new Uint8Array([255, 255, 255, 255])), 0xFFFFFFFF);
});

/* ---------- zipStore ---------- */

// ZIP'i bağımsız olarak geri okur: bitiş kaydı → merkez dizin → yerel başlık + veri
function oku(zip) {
  const v = new DataView(zip.buffer, zip.byteOffset, zip.byteLength);
  const son = zip.length - 22;
  assert.equal(v.getUint32(son, true), 0x06054b50, 'bitiş kaydı imzası');
  const sayi = v.getUint16(son + 10, true);
  assert.equal(v.getUint16(son + 8, true), sayi);
  let p = v.getUint32(son + 16, true);
  const kayitlar = [];
  for (let i = 0; i < sayi; i++) {
    assert.equal(v.getUint32(p, true), 0x02014b50, 'merkez dizin imzası');
    const bayrak = v.getUint16(p + 8, true);
    const yontem = v.getUint16(p + 10, true);
    const crc = v.getUint32(p + 16, true);
    const boyut = v.getUint32(p + 24, true);
    const nl = v.getUint16(p + 28, true), el = v.getUint16(p + 30, true), cl = v.getUint16(p + 32, true);
    const yerel = v.getUint32(p + 42, true);
    const ad = dec(zip.subarray(p + 46, p + 46 + nl));
    assert.equal(v.getUint32(yerel, true), 0x04034b50, 'yerel başlık imzası');
    assert.equal(v.getUint16(yerel + 6, true), bayrak, 'yerel başlık bayrağı merkez dizinle aynı');
    assert.equal(v.getUint32(yerel + 14, true), crc, 'yerel başlık CRC');
    assert.equal(v.getUint32(yerel + 18, true), boyut, 'yerel başlık sıkıştırılmış boyut');
    assert.equal(v.getUint32(yerel + 22, true), boyut, 'yerel başlık gerçek boyut');
    const yn = v.getUint16(yerel + 26, true), ye = v.getUint16(yerel + 28, true);
    assert.equal(dec(zip.subarray(yerel + 30, yerel + 30 + yn)), ad);
    const veri = zip.subarray(yerel + 30 + yn + ye, yerel + 30 + yn + ye + boyut);
    kayitlar.push({ ad, crc, boyut, bayrak, yontem, veri });
    p += 46 + nl + el + cl;
  }
  return kayitlar;
}

test('zipStore: her kaydın adı, CRC\'si, boyutu ve içeriği geri okununca aynıdır', () => {
  const dosyalar = [
    { name: 'a.txt', data: enc('merhaba') },
    { name: 'sayfalar/x.html', data: enc('<p>ş</p>') },
    { name: 'foto/bos.jpg', data: new Uint8Array(0) },
    { name: 'foto/ikili.bin', data: new Uint8Array([0, 1, 2, 253, 254, 255]) },
  ];
  const kayit = oku(zipStore(dosyalar, new Date(Date.UTC(2026, 11, 18, 10, 30, 8))));
  assert.equal(kayit.length, 4);
  kayit.forEach((k, i) => {
    assert.equal(k.ad, dosyalar[i].name);
    assert.equal(k.crc, crc32(dosyalar[i].data));
    assert.equal(k.boyut, dosyalar[i].data.length);
    assert.deepEqual([...k.veri], [...dosyalar[i].data]);
    assert.equal(k.yontem, 0, 'sıkıştırmasız');
  });
});

test('zipStore: Türkçe dosya adı korunur ve UTF-8 bayrağı (bit 11) açıktır', () => {
  const [k] = oku(zipStore([{ name: 'İçindekiler.html', data: enc('x') }]));
  assert.equal(k.ad, 'İçindekiler.html');
  assert.equal(k.bayrak & 0x0800, 0x0800);
});

test('zipStore: boş liste geçerli, boş bir ZIP verir (yalnız bitiş kaydı)', () => {
  const z = zipStore([]);
  assert.equal(z.length, 22);
  assert.equal(oku(z).length, 0);
});

test('zipStore: dışarı yazdıracak ad (.., baştaki /, \\) reddedilir', () => {
  for (const name of ['../x.jpg', 'a/../../x', '/etc/x', 'a\\b', '']) {
    assert.throws(() => zipStore([{ name, data: enc('x') }]), /ad/i, name);
  }
});

test('zipStore: python3 -m zipfile -t aynı dosyayı sağlam bulur (python3 yoksa atlanır)', (t) => {
  if (spawnSync('python3', ['--version']).status !== 0) { t.skip('python3 yok'); return; }
  const dir = mkdtempSync(join(tmpdir(), 'wiki-zip-'));
  try {
    const yol = join(dir, 't.zip');
    writeFileSync(yol, zipStore([{ name: 'İçindekiler.html', data: enc('<p>x</p>') }, { name: 'foto/a.jpg', data: new Uint8Array([1, 2, 3]) }]));
    const r = spawnSync('python3', ['-I', '-m', 'zipfile', '-t', yol], { cwd: dir, encoding: 'utf8' });
    assert.equal(r.status, 0, r.stdout + r.stderr);
  } finally { rmSync(dir, { recursive: true, force: true }); }
});

/* ---------- escapeHtml / pageToHtml ---------- */

test('escapeHtml: & < > " \' kaçışlanır', () => {
  assert.equal(escapeHtml('<b a="1">&'), '&lt;b a=&quot;1&quot;&gt;&amp;');
  assert.equal(escapeHtml("it's"), 'it&#39;s');
  assert.equal(escapeHtml(undefined), '');
});

const FOTO = '0b3c9a52-7d1e-4f60-8a2b-5c4d3e2f1a01.jpg';
const sayfa = (blocks, title = 'ÖRNEK: Sayfa') => ({ id: 'p1', category: 'prosedur', title, blocks, updated_at: '2026-12-12T09:30:00Z', published_at: '2026-12-12T09:30:00Z', archived_at: null, sort_order: 0 });
const href = (p) => `../foto/${p}`;

test('pageToHtml: başlıkta ve metinde <script> kaçışlanır', () => {
  const h = pageToHtml(sayfa([{ type: 'text', text: '<script>alert(1)</script>' }, { type: 'heading', text: '<img onerror=x>' }], '<script>x</script>'), href);
  assert.ok(!h.includes('<script'), 'ham <script> yok');
  assert.ok(!h.includes('<img onerror'));
  assert.ok(h.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
  assert.ok(h.startsWith('<!doctype html>'));
  assert.ok(h.includes('charset="utf-8"'));
});

test('pageToHtml: steps <ol>, warning, heading <h2> olur', () => {
  const h = pageToHtml(sayfa([{ type: 'steps', items: ['bir', 'iki'] }, { type: 'warning', text: 'dikkat' }, { type: 'heading', text: 'başlık' }]), href);
  assert.match(h, /<ol>\s*<li>bir<\/li>\s*<li>iki<\/li>\s*<\/ol>/);
  assert.match(h, /<h2[^>]*>başlık<\/h2>/);
  assert.ok(h.includes('dikkat'));
});

test('pageToHtml: https video noopener noreferrer bağlantısıdır; javascript: ve http: bağlantı olmaz', () => {
  const iyi = pageToHtml(sayfa([{ type: 'video', url: 'https://www.youtube.com/watch?v=a&b=c' }]), href);
  assert.match(iyi, /<a [^>]*href="https:\/\/www\.youtube\.com\/watch\?v=a&amp;b=c"[^>]*rel="noopener noreferrer"/);
  for (const url of ['javascript:alert(1)', 'http://evil.example/x', 'data:text/html,x']) {
    const h = pageToHtml(sayfa([{ type: 'video', url }]), href);
    assert.ok(!h.includes('href="javascript'), url);
    assert.ok(!h.includes(url.split(':')[0] + ':'), url);
  }
});

test('pageToHtml: fotoğraf photoHref ile bağlanır, açıklama kaçışlanır', () => {
  const h = pageToHtml(sayfa([{ type: 'image', path: FOTO, caption: 'a "b" <c>' }]), href);
  assert.ok(h.includes(`src="../foto/${FOTO}"`));
  assert.ok(h.includes('a &quot;b&quot; &lt;c&gt;'));
});

/* ---------- buildExportFiles ---------- */

const GOR = { type: 'image', path: FOTO, caption: '' };
const FOTO2 = '0b3c9a52-7d1e-4f60-8a2b-5c4d3e2f1a02.jpg';
const kur = (ek = {}) => ({
  pages: [sayfa([GOR, { type: 'text', text: 'a' }]), { ...sayfa([{ type: 'text', text: 'arşivlik' }], 'ÖRNEK: Arşivli'), id: 'p2', archived_at: '2026-12-13T00:00:00Z' }],
  drafts: [{ id: 'd1', page_id: null, category: 'otel', title: 'ÖRNEK: Taslak', blocks: [{ type: 'image', path: FOTO2 }], updated_at: '2026-12-14T00:00:00Z' }],
  photos: new Map([[FOTO, new Uint8Array([1, 2, 3])], [FOTO2, new Uint8Array([4, 5])]]),
  exportedAt: '2026-12-18T12:00:00Z',
  ...ek,
});
const adlar = (f) => f.map((x) => x.name);
const al = (f, ad) => f.find((x) => x.name === ad);

test('buildExportFiles: veri.json, index.html, sayfalar/<id>.html ve foto/<yol> üretir', () => {
  const f = buildExportFiles(kur());
  for (const ad of ['veri.json', 'index.html', 'sayfalar/p1.html', 'sayfalar/p2.html', `foto/${FOTO}`, `foto/${FOTO2}`]) assert.ok(adlar(f).includes(ad), ad);
  assert.deepEqual([...al(f, `foto/${FOTO}`).data], [1, 2, 3]);
  assert.ok(f.every((x) => x.data instanceof Uint8Array));
});

test('buildExportFiles: arşivli sayfalar ve taslaklar veri.json içinde bulunur; taslaktaki fotoğraf foto/ altındadır', () => {
  const v = JSON.parse(dec(al(buildExportFiles(kur()), 'veri.json').data));
  assert.deepEqual(v.sayfalar.map((p) => p.title).sort(), ['ÖRNEK: Arşivli', 'ÖRNEK: Sayfa']);
  assert.deepEqual(v.taslaklar.map((d) => d.title), ['ÖRNEK: Taslak']);
  assert.equal(v.disa_aktarma, '2026-12-18T12:00:00Z');
});

test('buildExportFiles: index.html sayfalara bağlanır, başlıklar kaçışlanır, arşiv ayrı bölümdedir', () => {
  const k = kur();
  k.pages[0].title = 'A <b>&</b>';
  const h = dec(al(buildExportFiles(k), 'index.html').data);
  assert.ok(h.includes('href="sayfalar/p1.html"'));
  assert.ok(h.includes('A &lt;b&gt;&amp;&lt;/b&gt;'));
  assert.ok(!h.includes('<b>&</b>'));
  assert.ok(h.indexOf('Arşiv') > h.indexOf('sayfalar/p1.html'));
  assert.ok(h.indexOf('sayfalar/p2.html') > h.indexOf('Arşiv'));
});

test('buildExportFiles: photos içinde olmayan fotoğraf yolu hata fırlatır ve yolu söyler', () => {
  const k = kur({ photos: new Map([[FOTO, new Uint8Array([1])]]) });
  assert.throws(() => buildExportFiles(k), (e) => e.message.includes(FOTO2));
});

test('buildExportFiles: IMAGE_PATH_RE\'ye uymayan yol (../x.jpg) hata fırlatır', () => {
  const k = kur();
  k.pages[0].blocks = [{ type: 'image', path: '../x.jpg' }];
  k.photos.set('../x.jpg', new Uint8Array([1]));
  assert.throws(() => buildExportFiles(k), /\.\.\/x\.jpg/);
});

test('buildExportFiles: toplam fotoğraf baytı maxBytes\'ı aşarsa hata verir ve boyutu megabayt yazar', () => {
  const k = kur({ photos: new Map([[FOTO, new Uint8Array(2 * 1024 * 1024)], [FOTO2, new Uint8Array(1)]]), maxBytes: 1024 * 1024 });
  assert.throws(() => buildExportFiles(k), (e) => /\b2 MB\b/.test(e.message) && /sınır 1 MB/.test(e.message));
});

test('buildExportFiles: sınırın tam altı kabul edilir; varsayılan sınır 200 MB', () => {
  assert.equal(MAX_BACKUP_BYTES, 200 * 1024 * 1024);
  const k = kur({ photos: new Map([[FOTO, new Uint8Array(10)], [FOTO2, new Uint8Array(10)]]), maxBytes: 20 });
  assert.doesNotThrow(() => buildExportFiles(k));
});

test('buildExportFiles: aynı fotoğraf iki yerde geçse de foto/ altında bir kez bulunur', () => {
  const k = kur();
  k.drafts[0].blocks = [{ type: 'image', path: FOTO }];
  const f = buildExportFiles(k);
  assert.equal(adlar(f).filter((a) => a === `foto/${FOTO}`).length, 1);
});

test('buildExportFiles: üretilen dosyalar zipStore ile paketlenip geri okunabilir', () => {
  const f = buildExportFiles(kur());
  assert.equal(oku(zipStore(f)).length, f.length);
});
