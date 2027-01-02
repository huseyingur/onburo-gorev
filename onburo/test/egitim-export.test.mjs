// Çalıştırma: cd onburo && node --test test/egitim-export.test.mjs
// Eğitim yedeği: veri.json (ham satırlar), program İçindekiler sayfaları, bölüm ve taslak sayfaları, kullanılan fotoğraflar.
import test from 'node:test';
import assert from 'node:assert/strict';
import { buildEgitimExportFiles } from '../lib/egitim/export.js';
import { zipStore } from '../lib/wiki/zip.js';

const dec = new TextDecoder();
const PROG1 = '10000000-0000-4000-8000-000000000001';
const PROG2 = '10000000-0000-4000-8000-000000000002';
const SEC1 = '20000000-0000-4000-8000-000000000001'; // yayında, taslağı var
const SEC2 = '20000000-0000-4000-8000-000000000002'; // yayınlanmamış, yalnız taslak
const SEC3 = '20000000-0000-4000-8000-000000000003'; // arşivde
const SUB1 = '30000000-0000-4000-8000-000000000001';
const SUB2 = '30000000-0000-4000-8000-000000000002'; // arşivde
const Q1 = '40000000-0000-4000-8000-000000000001';
const Q2 = '40000000-0000-4000-8000-000000000002'; // yalnızca testte
const Q3 = '40000000-0000-4000-8000-000000000003'; // arşivde
const FOTO_KULLANILAN = '50000000-0000-4000-8000-000000000001.jpg';
const FOTO_TASLAK = '50000000-0000-4000-8000-000000000002.jpg';
const FOTO_KULLANILMAYAN = '50000000-0000-4000-8000-000000000003.jpg';
const SCRIPT = '<script>alert(1)</script>';

function girdi() {
  const bayt = (n) => new Uint8Array([n, n, n]);
  return {
    programs: [
      { id: PROG1, user_group: 'receptionist', name: '', created_at: '2026-12-01T08:00:00+00:00', archived_at: null },
      { id: PROG2, user_group: 'bellboy', name: `Bellboy ${SCRIPT}`, created_at: '2026-12-02T08:00:00+00:00', archived_at: '2026-12-10T08:00:00+00:00' },
    ],
    sections: [
      { id: SEC2, program_id: PROG1, title: 'Yangın', sort_order: 2, target_days: 3, test_size: 10, repeat_months: null, published_at: null, created_at: '2026-12-03T08:00:00+00:00', archived_at: null },
      { id: SEC1, program_id: PROG1, title: `Karşılama ${SCRIPT}`, sort_order: 1, target_days: 7, test_size: 12, repeat_months: 12, published_at: '2026-12-05T08:00:00+00:00', created_at: '2026-12-03T08:00:00+00:00', archived_at: null },
      { id: SEC3, program_id: PROG2, title: 'Eski bölüm', sort_order: 1, target_days: 5, test_size: 10, repeat_months: 6, published_at: '2026-12-05T08:00:00+00:00', created_at: '2026-12-03T08:00:00+00:00', archived_at: '2026-12-10T08:00:00+00:00' },
    ],
    subsections: [
      { id: SUB2, section_id: SEC1, title: 'Eski ders', sort_order: 2, blocks: [{ type: 'text', text: 'Eski metin' }], published_at: '2026-12-05T08:00:00+00:00', archived_at: '2026-12-08T08:00:00+00:00' },
      { id: SUB1, section_id: SEC1, title: `Ders ${SCRIPT}`, sort_order: 1, published_at: '2026-12-05T08:00:00+00:00', archived_at: null,
        blocks: [
          { type: 'heading', text: 'Başlık' },
          { type: 'text', text: `Misafiri ${SCRIPT} karşıla` },
          { type: 'steps', items: ['Adım bir', 'Adım iki'] },
          { type: 'warning', text: 'Dikkat metni' },
          { type: 'image', path: FOTO_KULLANILAN, caption: 'Resepsiyon' },
          { type: 'video', url: 'https://example.com/v' },
        ] },
    ],
    questions: [
      { id: Q2, subsection_id: SUB1, body: 'İkinci soru?', options: [{ id: 'a', text: 'Bir' }, { id: 'b', text: 'İki' }], correct_option: 'b', test_only: true, sort_order: 2, archived_at: null },
      { id: Q1, subsection_id: SUB1, body: `Birinci soru ${SCRIPT}?`, options: [{ id: 'a', text: 'Evet' }, { id: 'b', text: `Hayır ${SCRIPT}` }], correct_option: 'a', test_only: false, sort_order: 1, archived_at: null },
      { id: Q3, subsection_id: SUB2, body: 'Eski soru?', options: [{ id: 'a', text: 'X' }, { id: 'b', text: 'Y' }], correct_option: 'a', test_only: false, sort_order: 1, archived_at: '2026-12-08T08:00:00+00:00' },
    ],
    drafts: [
      { id: '60000000-0000-4000-8000-000000000001', section_id: SEC1, updated_at: '2026-12-20T08:00:00.123456+00:00',
        body: { title: 'Karşılama (taslak)', target_days: 9, test_size: 10, subsections: [
          { id: SUB1, title: 'Taslak ders', blocks: [{ type: 'image', path: FOTO_TASLAK, caption: '' }, { type: 'text', text: 'Taslak metin' }],
            questions: [{ id: Q1, text: 'Taslak soru?', test_only: false, correct: 'y2', options: [{ id: 'y1', text: 'Taslak yanlış' }, { id: 'y2', text: 'Taslak doğru' }] },
              { id: Q2, text: 'Eksik soru', test_only: true, correct: null, options: [] }] },
        ] } },
      { id: '60000000-0000-4000-8000-000000000002', section_id: SEC2, updated_at: '2026-12-20T09:00:00+00:00',
        body: { title: 'Yangın', target_days: 3, test_size: 10, subsections: [] } },
    ],
    photos: new Map([[FOTO_KULLANILAN, bayt(1)], [FOTO_TASLAK, bayt(2)], [FOTO_KULLANILMAYAN, bayt(3)]]),
    exportedAt: '2026-12-21T12:00:00+00:00',
  };
}

const ada = (dosyalar) => Object.fromEntries(dosyalar.map((f) => [f.name, f.data]));
const metin = (dosyalar, ad) => dec.decode(ada(dosyalar)[ad]);
// <li ...> ... </li> öğelerinden metni içereni bulur
const liBul = (html, parca) => (html.match(/<li[^>]*>[\s\S]*?<\/li>/g) || []).filter((x) => x.includes(parca));

test('dosya listesi: veri.json, index.html, program, bölüm, taslak sayfaları ve fotoğraflar', () => {
  const adlar = buildEgitimExportFiles(girdi()).map((f) => f.name).sort();
  assert.deepEqual(adlar, [
    'bolumler/' + SEC1 + '.html', 'bolumler/' + SEC2 + '.html', 'bolumler/' + SEC3 + '.html',
    'foto/' + FOTO_KULLANILAN, 'foto/' + FOTO_TASLAK,
    'index.html',
    'programlar/' + PROG1 + '.html', 'programlar/' + PROG2 + '.html',
    'taslaklar/' + SEC1 + '.html', 'taslaklar/' + SEC2 + '.html',
    'veri.json',
  ].sort());
});

test('kullanılmayan fotoğraf yedeğe girmez, kullanılanlar bayt bayt aynıdır', () => {
  const g = girdi();
  const d = ada(buildEgitimExportFiles(g));
  assert.equal(d['foto/' + FOTO_KULLANILMAYAN], undefined);
  assert.deepEqual(d['foto/' + FOTO_KULLANILAN], g.photos.get(FOTO_KULLANILAN));
  assert.deepEqual(d['foto/' + FOTO_TASLAK], g.photos.get(FOTO_TASLAK));
});

test('veri.json: ham satırlar (arşivdekiler ve taslaklar dahil), kimlikler ve doğru cevaplar korunur', () => {
  const g = girdi();
  const v = JSON.parse(metin(buildEgitimExportFiles(g), 'veri.json'));
  assert.equal(v.surum, 1);
  assert.equal(v.disa_aktarma, g.exportedAt);
  assert.deepEqual(v.programlar.map((x) => x.id).sort(), [PROG1, PROG2].sort());
  assert.deepEqual(v.bolumler.map((x) => x.id).sort(), [SEC1, SEC2, SEC3].sort());
  assert.deepEqual(v.alt_bolumler.map((x) => x.id).sort(), [SUB1, SUB2].sort());
  assert.deepEqual(v.sorular.map((x) => x.id).sort(), [Q1, Q2, Q3].sort());
  assert.equal(v.sorular.find((x) => x.id === Q1).correct_option, 'a');
  assert.equal(v.sorular.find((x) => x.id === Q2).test_only, true);
  assert.equal(v.programlar.find((x) => x.id === PROG2).archived_at, '2026-12-10T08:00:00+00:00');
  assert.deepEqual(v.taslaklar.map((x) => x.section_id).sort(), [SEC1, SEC2].sort());
  assert.equal(v.taslaklar.find((x) => x.section_id === SEC1).body.subsections[0].questions[0].correct, 'y2');
  assert.equal(v.taslaklar.find((x) => x.section_id === SEC1).updated_at, '2026-12-20T08:00:00.123456+00:00');
});

test('HTML kaçışı: hiçbir sayfada çalışan <script> yok, metin kaçışlı görünür', () => {
  const dosyalar = buildEgitimExportFiles(girdi());
  for (const f of dosyalar.filter((x) => x.name.endsWith('.html'))) {
    const h = dec.decode(f.data);
    assert.ok(!h.includes('<script'), `${f.name} içinde <script var`);
  }
  const bolum = metin(dosyalar, `bolumler/${SEC1}.html`);
  assert.ok(bolum.includes('&lt;script&gt;alert(1)&lt;/script&gt;'));
  const index = metin(dosyalar, 'index.html');
  assert.ok(index.includes('Bellboy &lt;script&gt;'));
});

test('bölüm sayfası: ders blokları, sorular ve doğru cevap işareti', () => {
  const dosyalar = buildEgitimExportFiles(girdi());
  const h = metin(dosyalar, `bolumler/${SEC1}.html`);
  assert.ok(h.includes('Misafiri'));
  assert.ok(h.includes('<li>Adım bir</li>'));
  assert.ok(h.includes('Dikkat metni'));
  assert.ok(h.includes('src="../foto/' + FOTO_KULLANILAN + '"'));
  assert.ok(h.includes('href="https://example.com/v"'));
  // doğru cevap yalnızca doğru şıkta işaretli
  const evet = liBul(h, 'Evet');
  assert.equal(evet.length, 1);
  assert.match(evet[0], /Doğru/);
  const hayir = liBul(h, 'Hayır');
  assert.equal(hayir.length, 1);
  assert.doesNotMatch(hayir[0], /Doğru/);
  const iki = liBul(h, 'İki');
  assert.match(iki[0], /Doğru/);
  assert.doesNotMatch(liBul(h, 'Bir<')[0] || '', /Doğru/);
});

test('bölüm sayfası: "yalnızca testte" ve "Arşivde" etiketleri', () => {
  const h = metin(buildEgitimExportFiles(girdi()), `bolumler/${SEC1}.html`);
  assert.match(h, /İkinci soru\?[\s\S]{0,400}Yalnızca testte/);
  assert.equal((h.match(/Yalnızca testte/g) || []).length, 1, 'yalnızca bir soru yalnızca testte');
  assert.match(h, /Eski ders[\s\S]*Arşivde|Arşivde[\s\S]*Eski ders/);
  assert.ok(h.includes('Eski soru?'), 'arşivdeki soru da yedekte');
  // aktif alt bölüm arşivdekinden önce gelir
  assert.ok(h.indexOf('Birinci soru') < h.indexOf('Eski ders'));
  // sorular sort_order sırasıyla
  assert.ok(h.indexOf('Birinci soru') < h.indexOf('İkinci soru'));
});

test('bölüm sayfası: hedef süre, test soru sayısı ve durum', () => {
  const dosyalar = buildEgitimExportFiles(girdi());
  const yayinda = metin(dosyalar, `bolumler/${SEC1}.html`);
  assert.match(yayinda, /Hedef süre: 7 gün/);
  assert.match(yayinda, /Test: 12 soru/);
  assert.match(yayinda, /Yayında, değişiklik var/);
  assert.ok(yayinda.includes(`../taslaklar/${SEC1}.html`));
  const taslak = metin(dosyalar, `bolumler/${SEC2}.html`);
  assert.match(taslak, /Durum: Taslak/);
  assert.match(taslak, /Yayınlanmış içerik yok/);
  const arsiv = metin(dosyalar, `bolumler/${SEC3}.html`);
  assert.match(arsiv, /Durum: Arşivde/);
});

test('bölüm sayfası: tekrar aralığı doluysa "Tekrar aralığı: N ay", boşsa satır yok', () => {
  const dosyalar = buildEgitimExportFiles(girdi());
  assert.match(metin(dosyalar, `bolumler/${SEC1}.html`), /Hedef süre: 7 gün · Test: 12 soru · Tekrar aralığı: 12 ay/);
  assert.match(metin(dosyalar, `bolumler/${SEC3}.html`), /Tekrar aralığı: 6 ay/);
  assert.doesNotMatch(metin(dosyalar, `bolumler/${SEC2}.html`), /Tekrar aralığı/);
  assert.match(metin(dosyalar, `bolumler/${SEC2}.html`), /Hedef süre: 3 gün · Test: 10 soru<\/p>/);
});

test('bölüm sayfası: repeat_months alanı hiç yoksa (eski satır) satır yok ve hata yok', () => {
  const g = girdi();
  for (const b of g.sections) delete b.repeat_months;
  const dosyalar = buildEgitimExportFiles(g);
  for (const id of [SEC1, SEC2, SEC3]) assert.doesNotMatch(metin(dosyalar, `bolumler/${id}.html`), /Tekrar aralığı/);
});

test('veri.json: bölüm kayıtlarında repeat_months değeriyle (12 / null) bulunur; taslak sayfasında tekrar aralığı yok', () => {
  const dosyalar = buildEgitimExportFiles(girdi());
  const v = JSON.parse(metin(dosyalar, 'veri.json'));
  assert.equal(v.bolumler.find((x) => x.id === SEC1).repeat_months, 12);
  assert.equal(v.bolumler.find((x) => x.id === SEC2).repeat_months, null);
  assert.ok('repeat_months' in v.bolumler.find((x) => x.id === SEC2));
  assert.doesNotMatch(metin(dosyalar, `taslaklar/${SEC1}.html`), /Tekrar aralığı/);
});

test('taslak sayfası: taslağın içeriği, doğru cevabı ve eksik soru', () => {
  const dosyalar = buildEgitimExportFiles(girdi());
  const h = metin(dosyalar, `taslaklar/${SEC1}.html`);
  assert.ok(h.includes('Karşılama (taslak)'));
  assert.ok(h.includes('Taslak ders'));
  assert.ok(h.includes('Taslak metin'));
  assert.ok(h.includes('src="../foto/' + FOTO_TASLAK + '"'));
  assert.match(liBul(h, 'Taslak doğru')[0], /Doğru/);
  assert.doesNotMatch(liBul(h, 'Taslak yanlış')[0], /Doğru/);
  assert.ok(h.includes('Eksik soru'));
  assert.match(h, /Taslak \(henüz yayınlanmadı\)|henüz yayınlanmamış değişiklikler/);
});

test('program sayfası: İçindekiler sıralı, bölüm bağlantıları ve durumlar', () => {
  const dosyalar = buildEgitimExportFiles(girdi());
  const h = metin(dosyalar, `programlar/${PROG1}.html`);
  assert.ok(h.includes('Resepsiyonist programı'), 'adı boşsa pozisyon adı kullanılır');
  assert.ok(h.indexOf(`../bolumler/${SEC1}.html`) < h.indexOf(`../bolumler/${SEC2}.html`), 'sort_order sırası');
  assert.ok(h.includes('href="../index.html"'));
  assert.match(liBul(h, 'Karşılama')[0], /Yayında, değişiklik var/);
  assert.match(liBul(h, 'Yangın')[0], /Taslak/);
  const eski = metin(dosyalar, `programlar/${PROG2}.html`);
  assert.ok(eski.includes('Bellboy &lt;script&gt;'));
  assert.match(liBul(eski, 'Eski bölüm')[0], /Arşivde/);
});

test('index.html: açık programlar önce, arşivdekiler "Arşiv" başlığı altında; bağlantılar göreli', () => {
  const h = metin(buildEgitimExportFiles(girdi()), 'index.html');
  assert.ok(h.includes(`href="programlar/${PROG1}.html"`));
  assert.ok(h.includes(`href="programlar/${PROG2}.html"`));
  assert.ok(h.indexOf('Resepsiyonist programı') < h.indexOf('Arşiv'));
  assert.ok(h.indexOf('Arşiv') < h.indexOf('Bellboy'));
  assert.match(h, /Yedek tarihi/);
});

test('boş yedek: veri yoksa yalnızca veri.json ve index.html', () => {
  const d = buildEgitimExportFiles({ programs: [], sections: [], subsections: [], questions: [], drafts: [], photos: new Map(), exportedAt: '2026-12-21T12:00:00+00:00' });
  assert.deepEqual(d.map((f) => f.name).sort(), ['index.html', 'veri.json']);
});

test('fotoğraf yolu geçersizse, fotoğraf eksikse veya boyut aşılırsa hata fırlatır', () => {
  const g = girdi();
  g.subsections[1].blocks.push({ type: 'image', path: '../../etc/passwd.jpg' });
  assert.throws(() => buildEgitimExportFiles(g), /Geçersiz fotoğraf yolu/);

  const e = girdi();
  e.photos.delete(FOTO_TASLAK);
  assert.throws(() => buildEgitimExportFiles(e), /Fotoğraf eksik/);

  const b = girdi();
  assert.throws(() => buildEgitimExportFiles({ ...b, maxBytes: 5 }), /büyük/);
});

test('yedek ZIP\'e paketlenebilir', () => {
  const z = zipStore(buildEgitimExportFiles(girdi()), new Date('2026-12-21T12:00:00Z'));
  assert.ok(z instanceof Uint8Array);
  assert.equal(String.fromCharCode(z[0], z[1]), 'PK');
});
