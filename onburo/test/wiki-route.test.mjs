// Çalıştırma: cd onburo && node --test test/wiki-route.test.mjs
// Adres çubuğu (#anahtar/devam) bölme ve Bilgi Merkezi (#wiki/...) yönlendirmesi.
import test from 'node:test';
import assert from 'node:assert/strict';
import { splitHash } from '../lib/hash.js';
import { parseWikiRoute, routeAllowed, wikiHref } from '../lib/wiki/route.js';

const ID = '0b3c9a52-7d1e-4f60-8a2b-5c4d3e2f1a09';

test('splitHash: anahtar ve devamı ayırır', () => {
  assert.deepEqual(splitHash('#shift'), { key: 'shift', rest: '' });
  assert.deepEqual(splitHash('#wiki/duzenle/ab'), { key: 'wiki', rest: 'duzenle/ab' });
  assert.deepEqual(splitHash('wiki/acil'), { key: 'wiki', rest: 'acil' }); // baştaki # olmadan da
  assert.deepEqual(splitHash('#wiki/'), { key: 'wiki', rest: '' });
});

test('splitHash: boş ve bozuk girdi', () => {
  for (const h of ['', '#', undefined, null]) assert.deepEqual(splitHash(h), { key: '', rest: '' }, String(h));
});

test('parseWikiRoute: ana sayfa ve acil', () => {
  assert.deepEqual(parseWikiRoute(''), { view: 'home' });
  assert.deepEqual(parseWikiRoute('acil'), { view: 'acil' });
  assert.deepEqual(parseWikiRoute('acil/'), { view: 'acil' });
});

test('parseWikiRoute: yönetim, kategori, sayfa, düzenleyici', () => {
  assert.deepEqual(parseWikiRoute('yonetim'), { view: 'admin' });
  assert.deepEqual(parseWikiRoute('k/prosedur'), { view: 'cat', category: 'prosedur' });
  assert.deepEqual(parseWikiRoute('k/prosedur/'), { view: 'cat', category: 'prosedur' });
  assert.deepEqual(parseWikiRoute(`duzenle/${ID}`), { view: 'edit', id: ID });
  assert.deepEqual(parseWikiRoute(ID), { view: 'page', id: ID });
});

test('parseWikiRoute: bilinmeyen adresler ana sayfaya düşer', () => {
  for (const r of ['k/bilinmeyen', 'abc', 'k', 'k/', 'duzenle', 'duzenle/abc', `duzenle/${ID}/x`, `${ID}/x`, 'k/constructor', 'yonetim/x', undefined, null]) {
    assert.deepEqual(parseWikiRoute(r), { view: 'home' }, String(r));
  }
});

test('parseWikiRoute: büyük harfli uuid küçük harfe çevrilir', () => {
  assert.deepEqual(parseWikiRoute(ID.toUpperCase()), { view: 'page', id: ID });
});

test('routeAllowed: yönetim ve düzenleyici yalnızca yazarlara; okuma herkese', () => {
  assert.equal(routeAllowed({ view: 'admin' }, false), false);
  assert.equal(routeAllowed({ view: 'edit', id: ID }, false), false);
  assert.equal(routeAllowed({ view: 'admin' }, true), true);
  assert.equal(routeAllowed({ view: 'edit', id: ID }, true), true);
  for (const v of ['home', 'acil', 'cat', 'page']) assert.equal(routeAllowed({ view: v, id: ID }, false), true, v);
  assert.equal(routeAllowed(null, true), false);
});

test('wikiHref: adresler', () => {
  assert.equal(wikiHref.home, '#wiki');
  assert.equal(wikiHref.acil, '#wiki/acil');
  assert.equal(wikiHref.admin, '#wiki/yonetim');
  assert.equal(wikiHref.cat('prosedur'), '#wiki/k/prosedur');
  assert.equal(wikiHref.page(ID), `#wiki/${ID}`);
  assert.equal(wikiHref.edit(ID), `#wiki/duzenle/${ID}`);
});

test('wikiHref çıktısı parseWikiRoute ile geri çözülür', () => {
  const rest = (h) => splitHash(h).rest;
  assert.deepEqual(parseWikiRoute(rest(wikiHref.acil)), { view: 'acil' });
  assert.deepEqual(parseWikiRoute(rest(wikiHref.admin)), { view: 'admin' });
  assert.deepEqual(parseWikiRoute(rest(wikiHref.cat('otel'))), { view: 'cat', category: 'otel' });
  assert.deepEqual(parseWikiRoute(rest(wikiHref.page(ID))), { view: 'page', id: ID });
  assert.deepEqual(parseWikiRoute(rest(wikiHref.edit(ID))), { view: 'edit', id: ID });
  assert.deepEqual(parseWikiRoute(rest(wikiHref.home)), { view: 'home' });
});
