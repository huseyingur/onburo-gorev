// Çalıştırma: cd onburo && node --test test/egitim-ozet.test.mjs
// Programlar ekranındaki satır özeti: durum, görünen başlık, süre, test ve havuz sayıları, havuz uyarısı.
import test from 'node:test';
import assert from 'node:assert/strict';
import { bolumOzeti, programAdi, DURUM_ADI } from '../lib/egitim/ozet.js';
import { bosTaslak, yeniAltBolum, yeniSoru } from '../lib/egitim/taslak.js';

const yayinda = { id: 's1', title: 'Karşılama', target_days: 7, test_size: 10, published_at: '2026-12-05T08:00:00+00:00' };
const taslakBolum = { id: 's2', title: 'Yangın', target_days: 3, test_size: 12, published_at: null };

function taslakSatiri(soruSayisi, uzerine = {}) {
  const body = { ...bosTaslak('Taslak başlık'), target_days: 9, test_size: 11, ...uzerine };
  const a = yeniAltBolum();
  for (let i = 0; i < soruSayisi; i++) a.questions.push(yeniSoru());
  body.subsections.push(a);
  return { section_id: 's1', updated_at: '2026-12-20T08:00:00+00:00', body };
}

test('DURUM_ADI: üç durumun Türkçe adı', () => {
  assert.deepEqual(DURUM_ADI, { taslak: 'Taslak', yayinda: 'Yayında', degisiklik: 'Değişiklik var' });
});

test('yayındaki bölüm, taslağı yok: değerler bölüm satırından, havuz canlı sorulardan', () => {
  const o = bolumOzeti(yayinda, undefined, 12);
  assert.deepEqual(o, { durum: 'yayinda', baslik: 'Karşılama', hedefGun: 7, testSoru: 10, havuz: 12, uyari: '' });
});

test('yayındaki bölümün taslağı var: "Değişiklik var"; süre, test ve havuz taslaktan, başlık yayındakinden', () => {
  const o = bolumOzeti(yayinda, taslakSatiri(4), 12);
  assert.equal(o.durum, 'degisiklik');
  assert.equal(o.baslik, 'Karşılama');
  assert.equal(o.hedefGun, 9);
  assert.equal(o.testSoru, 11);
  assert.equal(o.havuz, 4);
  assert.equal(o.uyari, 'Havuz 4, test 11');
});

test('yayınlanmamış bölüm: "Taslak"; başlık taslaktan (boşsa bölüm satırından)', () => {
  const t = taslakSatiri(11);
  const o = bolumOzeti(taslakBolum, t, 0);
  assert.equal(o.durum, 'taslak');
  assert.equal(o.baslik, 'Taslak başlık');
  assert.equal(o.havuz, 11);
  assert.equal(o.uyari, '');
  const bos = taslakSatiri(11, { title: '   ' });
  assert.equal(bolumOzeti(taslakBolum, bos, 0).baslik, 'Yangın');
});

test('taslağı olmayan yayınlanmamış bölüm de çökmez', () => {
  const o = bolumOzeti(taslakBolum, undefined, 0);
  assert.deepEqual(o, { durum: 'taslak', baslik: 'Yangın', hedefGun: 3, testSoru: 12, havuz: 0, uyari: 'Havuz 0, test 12' });
});

test('havuz uyarısı yalnızca havuz test sayısından küçükse', () => {
  assert.equal(bolumOzeti(yayinda, undefined, 9).uyari, 'Havuz 9, test 10');
  assert.equal(bolumOzeti(yayinda, undefined, 10).uyari, '');
  assert.equal(bolumOzeti(yayinda, undefined, 11).uyari, '');
});

test('bozuk taslak gövdesi bölüm satırına geri düşer', () => {
  for (const body of [null, undefined, 5, 'x', [], { subsections: 'x' }]) {
    const o = bolumOzeti(yayinda, { section_id: 's1', body }, 12);
    assert.equal(o.durum, 'degisiklik');
    assert.equal(o.hedefGun, 7);
    assert.equal(o.testSoru, 10);
    assert.equal(o.havuz, 0, 'taslakta soru yok');
  }
});

test('programAdi: adı varsa o, yoksa pozisyon adı + " programı"', () => {
  assert.equal(programAdi({ user_group: 'receptionist', name: '' }), 'Resepsiyonist programı');
  assert.equal(programAdi({ user_group: 'bellboy', name: 'Bellboy 2027' }), 'Bellboy 2027');
  assert.equal(programAdi({ user_group: 'buggy' }), 'Buggy Driver programı');
  assert.equal(programAdi({ user_group: 'bilinmeyen', name: '' }), 'bilinmeyen programı');
});
