// Çalıştırma: cd onburo && node --test test/egitim-route.test.mjs
// Eğitim adresleri (#egitim/...): çözümleme, yetki ve bağlantılar. Asıl yetki veritabanındadır; burası yalnızca ekranı korur.
import test from 'node:test';
import assert from 'node:assert/strict';
import { parseEgitimRoute, routeAllowed, egitimHref } from '../lib/egitim/route.js';

const ID = '0b3c9a52-7d1e-4f60-8a2b-5c4d3e2f1a09';

test('parseEgitimRoute: kök ve bilinen görünümler', () => {
  assert.deepEqual(parseEgitimRoute(''), { view: 'home' });
  assert.deepEqual(parseEgitimRoute('programlar'), { view: 'programlar' });
  assert.deepEqual(parseEgitimRoute('mentor'), { view: 'mentor' });
  assert.deepEqual(parseEgitimRoute('atama'), { view: 'atama' });
  assert.deepEqual(parseEgitimRoute('rapor'), { view: 'rapor' });
});

test('parseEgitimRoute: kimlikli görünümler (kimlik küçük harfe çevrilir)', () => {
  for (const v of ['program', 'duzenle', 'bolum', 'ders', 'test']) {
    assert.deepEqual(parseEgitimRoute(`${v}/${ID}`), { view: v, id: ID }, v);
    assert.deepEqual(parseEgitimRoute(`${v}/${ID.toUpperCase()}`), { view: v, id: ID }, v + ' büyük harf');
  }
});

test('parseEgitimRoute: sondaki eğik çizgiler atılır', () => {
  assert.deepEqual(parseEgitimRoute('programlar/'), { view: 'programlar' });
  assert.deepEqual(parseEgitimRoute(`duzenle/${ID}//`), { view: 'duzenle', id: ID });
});

test('parseEgitimRoute: bozuk veya bilinmeyen adres ana sayfa olur', () => {
  for (const r of ['xyz', 'duzenle', 'duzenle/abc', `duzenle/${ID}/fazla`, `programlar/${ID}`, `mentor/${ID}`, 'program/', `ders/${ID}x`, '../etc', null, undefined, 5, {}]) {
    assert.deepEqual(parseEgitimRoute(r), { view: 'home' }, String(r));
  }
});

test('routeAllowed: yalnızca yazarlar programlar, program, düzenleyici ve atama görünümlerini açar', () => {
  for (const view of ['programlar', 'program', 'duzenle', 'atama']) {
    assert.equal(routeAllowed({ view }, { isEditor: true, isMentor: false }), true, view + ' yazar');
    assert.equal(routeAllowed({ view }, { isEditor: false, isMentor: true }), false, view + ' mentor');
    assert.equal(routeAllowed({ view }, { isEditor: false, isMentor: false }), false, view + ' personel');
    assert.equal(routeAllowed({ view }, {}), false, view + ' boş yetki');
  }
});

test('routeAllowed: rapor yazarlara ve mentorlara açık (mentor yalnızca kendi personelini görür; bunu veritabanı sınırlar), personele kapalı', () => {
  assert.equal(routeAllowed({ view: 'rapor' }, { isEditor: true, isMentor: false }), true);
  assert.equal(routeAllowed({ view: 'rapor' }, { isEditor: false, isMentor: true }), true);
  assert.equal(routeAllowed({ view: 'rapor' }, { isEditor: false, isMentor: false }), false);
  assert.equal(routeAllowed({ view: 'rapor' }, {}), false);
});

test('routeAllowed: mentor sekmesi mentorlara ve yazarlara açık', () => {
  assert.equal(routeAllowed({ view: 'mentor' }, { isEditor: false, isMentor: true }), true);
  assert.equal(routeAllowed({ view: 'mentor' }, { isEditor: true, isMentor: false }), true);
  assert.equal(routeAllowed({ view: 'mentor' }, { isEditor: false, isMentor: false }), false);
});

test('routeAllowed: ana sayfa, bölüm, ders ve test herkese açık (asıl denetim veritabanında)', () => {
  for (const view of ['home', 'bolum', 'ders', 'test']) {
    assert.equal(routeAllowed({ view }, { isEditor: false, isMentor: false }), true, view);
  }
});

test('routeAllowed: boş veya bilinmeyen görünüm, eksik yetki nesnesi güvenli tarafta kalır', () => {
  assert.equal(routeAllowed(null, { isEditor: true }), false);
  assert.equal(routeAllowed(undefined, { isEditor: true }), false);
  assert.equal(routeAllowed({ view: 'bilinmeyen' }, { isEditor: true }), false);
  assert.equal(routeAllowed({ view: 'programlar' }), false);
});

test('egitimHref: bağlantılar çözümlemeyle geri döner', () => {
  assert.equal(egitimHref.home, '#egitim');
  assert.equal(egitimHref.programlar, '#egitim/programlar');
  assert.equal(egitimHref.mentor, '#egitim/mentor');
  assert.equal(egitimHref.atama, '#egitim/atama');
  assert.equal(egitimHref.rapor, '#egitim/rapor');
  for (const v of ['program', 'duzenle', 'bolum', 'ders', 'test']) {
    const h = egitimHref[v](ID);
    assert.equal(h, `#egitim/${v}/${ID}`);
    assert.deepEqual(parseEgitimRoute(h.slice('#egitim/'.length)), { view: v, id: ID });
  }
  for (const v of ['programlar', 'mentor', 'atama', 'rapor']) {
    assert.deepEqual(parseEgitimRoute(egitimHref[v].slice('#egitim/'.length)), { view: v });
  }
});

// ===== Düzenli eğitim (tekrar) adresleri: #egitim/tekrar/<atama>[/ders/<alt> | /test] =====
const ID2 = 'e2000000-0000-4000-8000-000000000021';

test('parseEgitimRoute: tekrar adresleri (atama, ders, test); kimlikler küçük harfe çevrilir', () => {
  assert.deepEqual(parseEgitimRoute(`tekrar/${ID}`), { view: 'tekrar', id: ID });
  assert.deepEqual(parseEgitimRoute(`tekrar/${ID}/test`), { view: 'tekrartest', id: ID });
  assert.deepEqual(parseEgitimRoute(`tekrar/${ID}/ders/${ID2}`), { view: 'tekrarders', id: ID, altId: ID2 });
  assert.deepEqual(parseEgitimRoute(`tekrar/${ID.toUpperCase()}/ders/${ID2.toUpperCase()}`), { view: 'tekrarders', id: ID, altId: ID2 });
  assert.deepEqual(parseEgitimRoute(`tekrar/${ID}/`), { view: 'tekrar', id: ID });
});

test('parseEgitimRoute: bozuk uuid, eksik ve fazla parça ana sayfa olur', () => {
  for (const r of ['tekrar', 'tekrar/', 'tekrar/abc', `tekrar/${ID}x`, `tekrar/${ID}/ders`, `tekrar/${ID}/ders/abc`, `tekrar/${ID}/ders/${ID2}/fazla`,
    `tekrar/${ID}/test/fazla`, `tekrar/${ID}/bilinmeyen`, `tekrar/${ID}/ders/${ID2}x`, `tekrar/${ID}/TEST`, 'tekrar/../x']) {
    assert.deepEqual(parseEgitimRoute(r), { view: 'home' }, r);
  }
});

test('routeAllowed: tekrar görünümleri herkese açık (asıl denetim veritabanında)', () => {
  for (const view of ['tekrar', 'tekrarders', 'tekrartest']) {
    assert.equal(routeAllowed({ view }, { isEditor: false, isMentor: false }), true, view + ' personel');
    assert.equal(routeAllowed({ view }, { isEditor: true, isMentor: false }), true, view + ' yazar');
    assert.equal(routeAllowed({ view }, {}), true, view + ' boş yetki');
  }
});

test('egitimHref: tekrar bağlantıları çözümlemeyle geri döner', () => {
  assert.equal(egitimHref.tekrar(ID), `#egitim/tekrar/${ID}`);
  assert.equal(egitimHref.tekrarDers(ID, ID2), `#egitim/tekrar/${ID}/ders/${ID2}`);
  assert.equal(egitimHref.tekrarTest(ID), `#egitim/tekrar/${ID}/test`);
  assert.deepEqual(parseEgitimRoute(egitimHref.tekrar(ID).slice('#egitim/'.length)), { view: 'tekrar', id: ID });
  assert.deepEqual(parseEgitimRoute(egitimHref.tekrarDers(ID, ID2).slice('#egitim/'.length)), { view: 'tekrarders', id: ID, altId: ID2 });
  assert.deepEqual(parseEgitimRoute(egitimHref.tekrarTest(ID).slice('#egitim/'.length)), { view: 'tekrartest', id: ID });
});
