// Çalıştırma: cd onburo && node --test test/egitim-taslak.test.mjs
// Eğitim taslağı: biçim doğrulaması (SQL egitim_valid_taslak ile aynı örnekler), yayın öncesi eksik listesi, havuz sayısı ve veritabanı çağrıları.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { GROUPS } from '../lib/util.js';
import { fakeDb, kisa } from './helpers/fake-db.mjs';
import {
  EGITIM_GRUPLARI, TASLAK_LIMITS, yeniId, bosTaslak, yeniAltBolum, yeniSoru, yeniSecenek,
  validateTaslak, yayinHatalari, havuzSayisi, temizleTaslak, taslakBoyutuAsiyor,
  taslakAc, taslakKaydet, yayinla, kopyala, programOlustur, programArsivle, bolumOlustur, bolumSirala, bolumArsivle,
} from '../lib/egitim/taslak.js';

const ornekler = JSON.parse(readFileSync(new URL('./fixtures/egitim-taslak.json', import.meta.url), 'utf8'));
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const SEC = '5f1c2d3e-4a5b-4c6d-8e7f-0a1b2c3d4e5f';
const DAMGA = '2026-12-21T10:00:00.123456+00:00';

// Yayına hazır bir taslak: n alt bölüm, her birinde 4 soru (3 normal + 1 yalnızca testte), test_size 10
function tamTaslak(n = 3) {
  const t = bosTaslak('Karşılama');
  t.test_size = 10;
  for (let i = 0; i < n; i++) {
    const a = yeniAltBolum();
    a.title = `Ders ${i + 1}`;
    a.blocks = [{ type: 'text', text: 'Metin' }];
    for (let k = 0; k < 4; k++) {
      const s = yeniSoru();
      s.text = `Soru ${i + 1}.${k + 1}`;
      s.options[0].text = 'Evet';
      s.options[1].text = 'Hayır';
      s.correct = s.options[0].id;
      s.test_only = k === 3;
      a.questions.push(s);
    }
    t.subsections.push(a);
  }
  return t;
}

test('EGITIM_GRUPLARI: 8 pozisyon, etiketler GROUPS\'tan, migration_v69 ile aynı anahtarlar', () => {
  assert.deepEqual(EGITIM_GRUPLARI.map((g) => g.key), ['supervisor', 'shift_leader', 'receptionist', 'santralist', 'rezidans', 'bellboy', 'bellcaptain', 'buggy']);
  for (const g of EGITIM_GRUPLARI) assert.equal(g.label, GROUPS[g.key].label);
  const sql = readFileSync(new URL('../supabase/migration_v69.sql', import.meta.url), 'utf8');
  // Pozisyon listesi migration'da üç yerde geçer (tablo kısıtı, program_olustur, program_kopyala); hepsi aynı olmalı
  const listeler = [...sql.matchAll(/\(\s*('supervisor'[^)]*)\)/g)].map((m) => [...m[1].matchAll(/'([a-z_]+)'/g)].map((x) => x[1]).sort());
  assert.equal(listeler.length, 3, 'migration_v69.sql içinde 3 pozisyon listesi bulunmalı');
  const beklenen = EGITIM_GRUPLARI.map((g) => g.key).sort();
  for (const l of listeler) assert.deepEqual(l, beklenen);
});

test('yeniId: küçük harfli uuid, her seferinde farklı', () => {
  const a = yeniId();
  assert.match(a, UUID_RE);
  assert.notEqual(a, yeniId());
});

test('boş taslak ve yeni öğeler geçerli biçimdedir', () => {
  assert.deepEqual(validateTaslak(bosTaslak()), { ok: true });
  assert.equal(bosTaslak('Yangın').title, 'Yangın');
  assert.equal(bosTaslak().target_days, 7);
  assert.equal(bosTaslak().test_size, 10);
  const t = bosTaslak();
  const a = yeniAltBolum();
  assert.match(a.id, UUID_RE);
  assert.deepEqual(a.blocks, []);
  assert.deepEqual(a.questions, []);
  const s = yeniSoru();
  assert.match(s.id, UUID_RE);
  assert.equal(s.test_only, false);
  assert.equal(s.correct, null);
  assert.equal(s.options.length, 2);
  assert.notEqual(s.options[0].id, s.options[1].id);
  assert.equal(s.options[0].text, '');
  a.questions.push(s);
  t.subsections.push(a);
  assert.deepEqual(validateTaslak(t), { ok: true });
  const o = yeniSecenek();
  assert.deepEqual(Object.keys(o).sort(), ['id', 'text']);
  assert.ok(o.id.length >= 1 && o.id.length <= 20);
});

test('validateTaslak: fixture\'daki her örnek SQL ile aynı sonucu verir', () => {
  assert.ok(ornekler.length >= 60);
  for (const c of ornekler) {
    const s = validateTaslak(c.taslak);
    assert.equal(s.ok, c.ok, `${c.ad}: ${JSON.stringify(s)}`);
    if (!c.ok) assert.equal(typeof s.error, 'string', c.ad);
  }
});

test('validateTaslak: undefined ve diğer tür girdiler geçersiz (SQL tarafındaki NULL karşılığı)', () => {
  for (const x of [undefined, null, 5, 'x', true, []]) assert.equal(validateTaslak(x).ok, false, String(x));
});

test('validateTaslak: hata ilgili alt bölüm ve soruyu adıyla söyler', () => {
  const t = tamTaslak(2);
  t.subsections[1].questions[2].options[0].text = 'x'.repeat(301);
  const s = validateTaslak(t);
  assert.equal(s.ok, false);
  assert.match(s.error, /Alt bölüm 2/);
  assert.match(s.error, /soru 3/);
});

test('validateTaslak: blok hatası alt bölüm numarasıyla gelir', () => {
  const t = tamTaslak(2);
  t.subsections[0].blocks = [{ type: 'video', url: 'http://x.com' }];
  const s = validateTaslak(t);
  assert.equal(s.ok, false);
  assert.match(s.error, /Alt bölüm 1/);
  assert.match(s.error, /1\. blok/);
});

test('yayinHatalari: tam taslakta boş döner', () => {
  assert.deepEqual(yayinHatalari(tamTaslak(3)), []);
});

test('yayinHatalari: boş taslakta başlık, alt bölüm ve havuz eksikleri', () => {
  const h = yayinHatalari(bosTaslak());
  assert.deepEqual(h, [
    'Bölüm başlığı boş.',
    'En az bir alt bölüm gerekli.',
    'Soru havuzu (0) test soru sayısından (10) az; en az 10 soru gerekli.',
  ]);
});

test('yayinHatalari: her eksiklik maddesi için tam bir mesaj', () => {
  const sade = (degis) => { const t = tamTaslak(3); degis(t); return yayinHatalari(t); };

  assert.deepEqual(sade((t) => { t.title = '   '; }), ['Bölüm başlığı boş.']);
  assert.deepEqual(sade((t) => { t.subsections[1].title = ''; }), ['Alt bölüm 2: başlık boş.']);
  assert.deepEqual(sade((t) => { t.subsections[2].blocks = [{ type: 'heading', text: 'Yalnız başlık' }]; }),
    ['Alt bölüm 3: dersin en az bir metin veya adımlar bloğu olmalı.']);
  assert.deepEqual(sade((t) => { t.subsections[0].blocks = [{ type: 'steps', items: ['a'] }]; }), [], 'adımlar bloğu yeter');
  assert.deepEqual(sade((t) => { t.subsections[0].questions[0].text = '  '; }), ['Alt bölüm 1, soru 1: soru metni boş.']);
  assert.deepEqual(sade((t) => { t.subsections[0].questions[1].options.pop(); }),
    ['Alt bölüm 1, soru 2: seçenek sayısı 2 ile 5 arasında olmalı (şimdi 1).']);
  assert.deepEqual(sade((t) => { t.subsections[0].questions[1].options[1].text = ' '; }),
    ['Alt bölüm 1, soru 2: seçenek metni boş.']);
  assert.deepEqual(sade((t) => { t.subsections[0].questions[1].options[1].text = ' Evet '; }),
    ['Alt bölüm 1, soru 2: seçenek metinleri tekrarlı.']);
  assert.deepEqual(sade((t) => { t.subsections[0].questions[1].options[1].id = t.subsections[0].questions[1].options[0].id; }),
    ['Alt bölüm 1, soru 2: seçenek kimlikleri tekrarlı.']);
  assert.deepEqual(sade((t) => { t.subsections[0].questions[1].correct = null; }),
    ['Alt bölüm 1, soru 2: doğru seçenek seçilmemiş veya seçenekler arasında yok.']);
  assert.deepEqual(sade((t) => { t.subsections[0].questions[1].correct = 'yok-boyle-secenek'; }),
    ['Alt bölüm 1, soru 2: doğru seçenek seçilmemiş veya seçenekler arasında yok.']);
  assert.deepEqual(sade((t) => { delete t.subsections[0].questions[1].correct; }),
    ['Alt bölüm 1, soru 2: doğru seçenek seçilmemiş veya seçenekler arasında yok.']);
});

test('yayinHatalari: yalnızca testte olmayan soru sayısı 3–5 olmalı', () => {
  // 2 normal soru (3 yerine) + 2 yalnızca testte: toplam 4
  const az = tamTaslak(3);
  az.subsections[0].questions[2].test_only = true; // artık 2 normal
  assert.deepEqual(yayinHatalari(az), ['Alt bölüm 1: yalnızca testte olmayan soru sayısı 3 ile 5 arasında olmalı (şimdi 2).']);
  // 7 normal soru
  const cok = tamTaslak(3);
  for (let k = 0; k < 3; k++) {
    const s = yeniSoru();
    s.text = `Ek ${k}`; s.options[0].text = 'a'; s.options[1].text = 'b'; s.correct = s.options[0].id;
    cok.subsections[1].questions.push(s);
  }
  cok.subsections[1].questions[3].test_only = false; // 3 + 1 + 3 = 7 normal
  assert.deepEqual(yayinHatalari(cok), ['Alt bölüm 2: yalnızca testte olmayan soru sayısı 3 ile 5 arasında olmalı (şimdi 7).']);
  // sınırlar: 3 ve 5 geçerli
  const s5 = tamTaslak(3);
  const ek = yeniSoru(); ek.text = 'Beşinci'; ek.options[0].text = 'a'; ek.options[1].text = 'b'; ek.correct = ek.options[0].id;
  s5.subsections[0].questions[3].test_only = false; // 4 normal
  s5.subsections[0].questions.push(ek); // 5 normal
  assert.deepEqual(yayinHatalari(s5), []);
});

test('yayinHatalari: 6 seçenek taslak biçimini bozar; tek madde olarak söylenir', () => {
  const t = tamTaslak(3);
  for (let k = 0; k < 4; k++) { const o = yeniSecenek(); o.text = `x${k}`; t.subsections[0].questions[0].options.push(o); }
  const h = yayinHatalari(t);
  assert.equal(h.length, 1);
  assert.match(h[0], /Alt bölüm 1, soru 1/);
});

test('yayinHatalari: kimlikler tekrarlıysa tek madde', () => {
  const t = tamTaslak(3);
  t.subsections[1].id = t.subsections[0].id;
  assert.deepEqual(yayinHatalari(t), ['Kimlikler tekrarlı (alt bölüm veya soru).']);
  const u = tamTaslak(3);
  u.subsections[1].questions[0].id = u.subsections[0].questions[0].id;
  assert.deepEqual(yayinHatalari(u), ['Kimlikler tekrarlı (alt bölüm veya soru).']);
});

test('yayinHatalari: havuz test soru sayısından küçükse söyler', () => {
  const t = tamTaslak(2); // 8 soru
  assert.deepEqual(yayinHatalari(t), ['Soru havuzu (8) test soru sayısından (10) az; en az 10 soru gerekli.']);
  t.test_size = 15;
  assert.deepEqual(yayinHatalari(t), ['Soru havuzu (8) test soru sayısından (15) az; en az 15 soru gerekli.']);
  t.test_size = 10;
  assert.deepEqual(yayinHatalari(tamTaslak(3)), [], '12 soru, test 10');
});

test('yayinHatalari: birden çok eksik hepsi tek listede, SQL sırasıyla', () => {
  const t = tamTaslak(3);
  t.title = '';
  t.subsections[0].title = '';
  t.subsections[0].questions[0].text = '';
  t.subsections[2].questions[0].correct = null;
  assert.deepEqual(yayinHatalari(t), [
    'Bölüm başlığı boş.',
    'Alt bölüm 1: başlık boş.',
    'Alt bölüm 1, soru 1: soru metni boş.',
    'Alt bölüm 3, soru 1: doğru seçenek seçilmemiş veya seçenekler arasında yok.',
  ]);
});

test('yayinHatalari: biçimi bozuk taslakta tek madde (biçim hatası) döner', () => {
  for (const x of [null, undefined, 5, 'x', []]) {
    const h = yayinHatalari(x);
    assert.equal(h.length, 1, String(x));
    assert.equal(typeof h[0], 'string');
  }
  const t = tamTaslak(3);
  t.test_size = 3;
  const h = yayinHatalari(t);
  assert.equal(h.length, 1);
  assert.match(h[0], /test/i);
});

test('havuzSayisi: tüm sorular (yalnızca testte olanlar dahil) sayılır', () => {
  assert.equal(havuzSayisi(bosTaslak()), 0);
  assert.equal(havuzSayisi(tamTaslak(3)), 12);
  assert.equal(havuzSayisi(null), 0);
  assert.equal(havuzSayisi({ subsections: 'x' }), 0);
  assert.equal(havuzSayisi({ subsections: [{ questions: [{}, {}] }, {}] }), 2);
});

test('temizleTaslak: metinleri kırpar, boş blokları atar, soru ve seçenekleri korur; girdiyi değiştirmez', () => {
  const t = tamTaslak(1);
  t.title = '  Karşılama  ';
  t.subsections[0].title = ' Ders ';
  t.subsections[0].blocks = [{ type: 'text', text: '  Merhaba ' }, { type: 'text', text: '   ' }, { type: 'steps', items: [' a ', ''] }];
  t.subsections[0].questions[0].text = '  Soru?  ';
  t.subsections[0].questions[0].options[0].text = ' Evet ';
  t.subsections[0].questions.push(yeniSoru()); // eksik soru taslakta korunur
  const kopya = JSON.stringify(t);
  const c = temizleTaslak(t);
  assert.equal(JSON.stringify(t), kopya, 'girdi değişmedi');
  assert.equal(c.title, 'Karşılama');
  assert.equal(c.subsections[0].title, 'Ders');
  assert.deepEqual(c.subsections[0].blocks, [{ type: 'text', text: 'Merhaba' }, { type: 'steps', items: ['a'] }]);
  assert.equal(c.subsections[0].questions[0].text, 'Soru?');
  assert.equal(c.subsections[0].questions[0].options[0].text, 'Evet');
  assert.equal(c.subsections[0].questions.length, 5, 'eksik soru atılmaz');
  assert.deepEqual(validateTaslak(c), { ok: true });
});

test('temizleTaslak: bilinmeyen anahtarları düşürür, correct yoksa null yapar', () => {
  const t = tamTaslak(1);
  t.extra = 1;
  t.subsections[0].extra = 2;
  t.subsections[0].questions[0].extra = 3;
  t.subsections[0].questions[0].options[0].extra = 4;
  delete t.subsections[0].questions[1].correct;
  const c = temizleTaslak(t);
  assert.deepEqual(Object.keys(c).sort(), ['subsections', 'target_days', 'test_size', 'title']);
  assert.deepEqual(Object.keys(c.subsections[0]).sort(), ['blocks', 'id', 'questions', 'title']);
  assert.deepEqual(Object.keys(c.subsections[0].questions[0]).sort(), ['correct', 'id', 'options', 'test_only', 'text']);
  assert.deepEqual(Object.keys(c.subsections[0].questions[0].options[0]).sort(), ['id', 'text']);
  assert.equal(c.subsections[0].questions[1].correct, null);
});

test('temizleTaslak: bozuk girdide hata fırlatmaz, doğrulamada elenir', () => {
  for (const x of [null, undefined, 5, 'x', []]) {
    assert.doesNotThrow(() => temizleTaslak(x));
    assert.equal(validateTaslak(temizleTaslak(x)).ok, false);
  }
});

test('taslakBoyutuAsiyor: küçük taslak geçer, çok büyük taslak aşar', () => {
  assert.equal(taslakBoyutuAsiyor(tamTaslak(3)), false);
  const b = tamTaslak(1);
  b.subsections[0].blocks = Array.from({ length: 100 }, () => ({ type: 'text', text: 'ş'.repeat(5000) }));
  assert.equal(taslakBoyutuAsiyor(b), true);
  assert.ok(TASLAK_LIMITS.bayt > 0 && TASLAK_LIMITS.bayt <= 1048576);
});

// ----- veritabanı çağrıları -----

test('taslakAc: önce egitim_taslak_ac, sonra taslağı ve damgayı metin olarak okur', async () => {
  const govde = tamTaslak(1);
  const db = fakeDb([{ data: DAMGA, error: null }, { data: { body: govde, updated_at: DAMGA }, error: null }]);
  const r = await taslakAc({ db, sectionId: SEC });
  assert.deepEqual(r, { body: govde, updatedAt: DAMGA });
  assert.equal(db.calls[0].kind, 'rpc');
  assert.equal(db.calls[0].name, 'egitim_taslak_ac');
  assert.deepEqual(db.calls[0].args, { p_section: SEC });
  assert.equal(db.calls[1].name, 'egitim_drafts');
  assert.deepEqual(kisa(db.calls[1]), [['select', 'body, updated_at'], ['eq', 'section_id', SEC], ['single']]);
});

test('taslakAc: işlev veya okuma hatasında hatayı olduğu gibi fırlatır', async () => {
  const hata = { message: 'Arşivdeki bölüm düzenlenemez.' };
  await assert.rejects(taslakAc({ db: fakeDb([{ data: null, error: hata }]), sectionId: SEC }), (e) => e === hata);
  const hata2 = { message: 'okuma' };
  await assert.rejects(taslakAc({ db: fakeDb([{ data: DAMGA, error: null }, { data: null, error: hata2 }]), sectionId: SEC }), (e) => e === hata2);
});

test('taslakKaydet: temizler, doğrular, iyimser kilitle günceller ve yeni damgayı döner', async () => {
  const yeni = '2026-12-21T10:05:00.654321+00:00';
  const db = fakeDb([{ data: [{ updated_at: yeni }], error: null }]);
  const t = tamTaslak(2);
  t.title = '  Karşılama ';
  const damga = await taslakKaydet({ db, sectionId: SEC, body: t, expectedUpdatedAt: DAMGA });
  assert.equal(damga, yeni);
  const adimlar = kisa(db.calls[0]);
  assert.equal(db.calls[0].name, 'egitim_drafts');
  assert.equal(adimlar[0][0], 'update');
  assert.equal(adimlar[0][1].body.title, 'Karşılama', 'kaydedilen gövde temizlenmiş');
  assert.deepEqual(Object.keys(adimlar[0][1]), ['body'], 'yalnızca body güncellenir');
  assert.deepEqual(adimlar.slice(1), [['eq', 'section_id', SEC], ['eq', 'updated_at', DAMGA], ['select', 'updated_at']]);
});

test('taslakKaydet: 0 satır çakışmadır (code = conflict)', async () => {
  for (const data of [[], null]) {
    const db = fakeDb([{ data, error: null }]);
    await assert.rejects(taslakKaydet({ db, sectionId: SEC, body: tamTaslak(1), expectedUpdatedAt: DAMGA }), (e) => {
      assert.ok(e instanceof Error);
      assert.equal(e.code, 'conflict');
      assert.equal(e.message, 'Taslak değişmiş; sayfayı yenileyin.');
      return true;
    });
  }
});

test('taslakKaydet: geçersiz gövde veritabanına gitmeden reddedilir (code = invalid)', async () => {
  const db = fakeDb([]);
  const t = tamTaslak(1);
  t.subsections[0].questions[0].options = Array.from({ length: 6 }, () => yeniSecenek());
  await assert.rejects(taslakKaydet({ db, sectionId: SEC, body: t, expectedUpdatedAt: DAMGA }), (e) => {
    assert.ok(e instanceof Error);
    assert.equal(e.code, 'invalid');
    assert.match(e.message, /Alt bölüm 1/);
    return true;
  });
  assert.equal(db.calls.length, 0);
});

test('taslakKaydet: çok büyük gövde veritabanına gitmeden reddedilir', async () => {
  const db = fakeDb([]);
  const b = tamTaslak(1);
  b.subsections[0].blocks = Array.from({ length: 100 }, () => ({ type: 'text', text: 'ş'.repeat(5000) }));
  await assert.rejects(taslakKaydet({ db, sectionId: SEC, body: b, expectedUpdatedAt: DAMGA }), (e) => e.code === 'invalid' && /büyük/.test(e.message));
  assert.equal(db.calls.length, 0);
});

test('taslakKaydet: veritabanı hatasını olduğu gibi fırlatır', async () => {
  const hata = { message: 'permission denied', code: '42501' };
  const db = fakeDb([{ data: null, error: hata }]);
  await assert.rejects(taslakKaydet({ db, sectionId: SEC, body: tamTaslak(1), expectedUpdatedAt: DAMGA }), (e) => e === hata);
});

test('yayinla: egitim_yayinla çağrılır; başarıda ok, hatada hata metni', async () => {
  const db = fakeDb([{ data: null, error: null }]);
  assert.deepEqual(await yayinla({ db, sectionId: SEC, expectedUpdatedAt: DAMGA }), { ok: true });
  assert.equal(db.calls[0].kind, 'rpc');
  assert.equal(db.calls[0].name, 'egitim_yayinla');
  assert.deepEqual(db.calls[0].args, { p_section: SEC, p_expected_updated_at: DAMGA });
  const hata = { message: 'Taslak değişmiş; sayfayı yenileyin.' };
  assert.deepEqual(await yayinla({ db: fakeDb([{ data: null, error: hata }]), sectionId: SEC, expectedUpdatedAt: DAMGA }), { ok: false, error: hata });
});

test('kopyala: egitim_program_kopyala çağrılır; başarıda program kimliği', async () => {
  const PID = '11111111-2222-4333-8444-555555555555';
  const db = fakeDb([{ data: PID, error: null }]);
  assert.deepEqual(await kopyala({ db, fromGroup: 'receptionist', toGroup: 'santralist' }), { ok: true, programId: PID });
  assert.equal(db.calls[0].name, 'egitim_program_kopyala');
  assert.deepEqual(db.calls[0].args, { p_from_group: 'receptionist', p_to_group: 'santralist' });
  const hata = { message: 'Hedef pozisyonda bölüm var; üzerine yazılmaz.' };
  assert.deepEqual(await kopyala({ db: fakeDb([{ data: null, error: hata }]), fromGroup: 'receptionist', toGroup: 'santralist' }), { ok: false, error: hata });
});

test('program ve bölüm işlevleri doğru rpc adı ve parametrelerle çağrılır', async () => {
  const PID = '11111111-2222-4333-8444-555555555555';
  const O1 = 'aaaaaaaa-2222-4333-8444-555555555555';
  const O2 = 'bbbbbbbb-2222-4333-8444-555555555555';
  const ok = (data = null) => ({ data, error: null });

  let db = fakeDb([ok(PID)]);
  assert.deepEqual(await programOlustur({ db, group: 'bellboy', name: 'Bellboy programı' }), { ok: true, id: PID });
  assert.deepEqual([db.calls[0].name, db.calls[0].args], ['egitim_program_olustur', { p_group: 'bellboy', p_name: 'Bellboy programı' }]);

  db = fakeDb([ok(PID)]);
  await programOlustur({ db, group: 'bellboy' });
  assert.deepEqual(db.calls[0].args, { p_group: 'bellboy', p_name: '' });

  db = fakeDb([ok()]);
  assert.deepEqual(await programArsivle({ db, programId: PID }), { ok: true });
  assert.deepEqual([db.calls[0].name, db.calls[0].args], ['egitim_program_arsivle', { p_program: PID }]);

  db = fakeDb([ok(SEC)]);
  assert.deepEqual(await bolumOlustur({ db, programId: PID, title: 'Karşılama' }), { ok: true, id: SEC });
  assert.deepEqual([db.calls[0].name, db.calls[0].args], ['egitim_bolum_olustur', { p_program: PID, p_title: 'Karşılama' }]);

  db = fakeDb([ok()]);
  assert.deepEqual(await bolumSirala({ db, programId: PID, order: [O1, O2] }), { ok: true });
  assert.deepEqual([db.calls[0].name, db.calls[0].args], ['egitim_bolum_sirala', { p_program: PID, p_order: [O1, O2] }]);

  db = fakeDb([ok()]);
  assert.deepEqual(await bolumArsivle({ db, sectionId: SEC }), { ok: true });
  assert.deepEqual([db.calls[0].name, db.calls[0].args], ['egitim_bolum_arsivle', { p_section: SEC }]);

  const hata = { message: 'Bu işlem için yetkiniz yok.', code: '42501' };
  assert.deepEqual(await programArsivle({ db: fakeDb([{ data: null, error: hata }]), programId: PID }), { ok: false, error: hata });
  assert.deepEqual(await bolumOlustur({ db: fakeDb([{ data: null, error: hata }]), programId: PID, title: 'x' }), { ok: false, error: hata });
});
