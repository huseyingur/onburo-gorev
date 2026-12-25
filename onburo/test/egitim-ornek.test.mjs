// Çalıştırma: cd onburo && node --test test/egitim-ornek.test.mjs
// ÖRNEK Resepsiyonist içeriği (yalnızca deneme için): JSON'un yayın kurallarına uyduğu, her yerde ÖRNEK diye işaretlendiği ve
// üretilmiş SQL dosyasının JSON ile güncel kaldığı denetlenir. İçerik otelin gerçek prosedürü değildir.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { validateTaslak, yayinHatalari, havuzSayisi } from '../lib/egitim/taslak.js';
import { uretSql } from '../supabase/ornek/uret-sql.mjs';

const oku = (yol) => readFileSync(new URL(yol, import.meta.url), 'utf8');
const ornek = JSON.parse(oku('../supabase/ornek/resepsiyonist-ornek.json'));
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

// Yayın işlevinin göreceği taslak gövdesi (JSON'daki sort_order sıralamasıyla)
const taslakOf = (b) => ({
  title: b.title, target_days: b.target_days, test_size: b.test_size,
  subsections: [...b.subsections].sort((x, y) => x.sort_order - y.sort_order).map((a) => ({
    id: a.id, title: a.title, blocks: a.blocks,
    questions: [...a.questions].sort((x, y) => x.sort_order - y.sort_order).map((q) => ({ id: q.id, text: q.text, test_only: q.test_only, correct: q.correct, options: q.options })),
  })),
});
const hepsi = (f) => ornek.sections.flatMap((b) => b.subsections.flatMap(f));

test('ÖRNEK içerik: pozisyon Resepsiyonist, 2 bölüm, 5 alt bölüm, 24 soru, 7 yalnızca-testte', () => {
  assert.equal(ornek.group, 'receptionist');
  assert.equal(ornek.sections.length, 2);
  assert.equal(hepsi((a) => [a]).length, 5);
  assert.equal(hepsi((a) => a.questions).length, 24);
  assert.equal(hepsi((a) => a.questions.filter((q) => q.test_only)).length, 7);
});

test('her bölüm yayın kurallarına uyar (biçim ve eksiksizlik)', () => {
  for (const b of ornek.sections) {
    const t = taslakOf(b);
    assert.deepEqual(validateTaslak(t), { ok: true }, b.title);
    assert.deepEqual(yayinHatalari(t), [], b.title);
    assert.ok(havuzSayisi(t) >= t.test_size, `${b.title}: havuz ${havuzSayisi(t)} < test ${t.test_size}`);
  }
});

test('kimlikler geçerli ve benzersiz uuid; sıralar 1..n', () => {
  const idler = [ornek.id, ornek.sections.map((b) => b.id), hepsi((a) => [a.id]), hepsi((a) => a.questions.map((q) => q.id))].flat();
  assert.ok(idler.every((x) => UUID_RE.test(x)));
  assert.equal(new Set(idler).size, idler.length);
  assert.deepEqual(ornek.sections.map((b) => b.sort_order), [1, 2]);
  for (const b of ornek.sections) assert.deepEqual(b.subsections.map((a) => a.sort_order), b.subsections.map((_, i) => i + 1));
});

test('program, bölüm ve alt bölüm başlıklarının hepsi ÖRNEK ile başlar', () => {
  const basliklar = [ornek.name, ...ornek.sections.map((b) => b.title), ...hepsi((a) => [a.title])];
  assert.equal(basliklar.length, 1 + 2 + 5);
  for (const t of basliklar) assert.ok(t.startsWith('ÖRNEK'), t);
});

test('her dersin ilk bloğu ÖRNEK uyarısıdır', () => {
  for (const a of hepsi((x) => [x])) {
    assert.equal(a.blocks[0].type, 'warning', a.title);
    assert.ok(a.blocks[0].text.startsWith('ÖRNEK'), a.title);
    assert.match(a.blocks[0].text, /gerçek prosedürü veya kuralı değildir/);
  }
});

test('ders metinlerinde rakam (süre, sayı, eşik) geçmez: yalnızca genel hizmet ilkesi', () => {
  for (const a of hepsi((x) => [x])) {
    const metin = JSON.stringify(a.blocks.map((b) => [b.text, b.items, b.caption]));
    assert.doesNotMatch(metin, /\d/, a.title);
  }
});

test('üretilmiş SQL dosyası JSON ve üreticiyle güncel (üretici yeniden çalıştırılınca aynı çıktı)', () => {
  assert.ok(existsSync(new URL('../supabase/ornek/ornek_resepsiyonist.sql', import.meta.url)), 'ornek_resepsiyonist.sql yok: node supabase/ornek/uret-sql.mjs');
  assert.equal(oku('../supabase/ornek/ornek_resepsiyonist.sql'), uretSql(ornek));
});

test('SQL dosyası: büyük uyarı başta, migration değil (schema.sql ve migration listesinde yok)', () => {
  const sql = oku('../supabase/ornek/ornek_resepsiyonist.sql');
  assert.match(sql.split('\n').slice(0, 12).join('\n'), /YALNIZCA TEST DALINDA ÇALIŞTIRIN/);
  assert.match(sql, /Canlıda çalıştırmayın: Resepsiyonist pozisyonunun program yerini tutar\. Silmek için Programlar ekranından programı arşivleyin\./);
  assert.doesNotMatch(oku('../supabase/schema.sql'), /ÖRNEK — Misafirle ilk temas/);
  assert.doesNotMatch(oku('./sql/run.sh'), /ornek_resepsiyonist/);
});

test('SQL üretici: tırnak işaretlerini kaçırır, yayınlanmış bölüm üretir, her yerde sabit kimlik kullanır', () => {
  const kucuk = { id: 'aaaaaaaa-0000-4000-8000-000000000001', group: 'receptionist', name: "ÖRNEK — 'tırnaklı'", sections: [] };
  const sql = uretSql(kucuk);
  assert.match(sql, /'ÖRNEK — ''tırnaklı'''/);
  const tam = oku('../supabase/ornek/ornek_resepsiyonist.sql');
  assert.equal((tam.match(/published_at/g) || []).length >= 1, true);
  for (const b of ornek.sections) assert.ok(tam.includes(`'${b.id}'`));
  assert.doesNotMatch(tam, /gen_random_uuid|\bnow\(\)\s*\+/);
});
