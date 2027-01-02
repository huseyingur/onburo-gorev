/* Eğitim yedeği: programları, bölümleri, dersleri, soruları ve taslakları okunabilir HTML'e ve veri.json'a çevirir
   (ZIP'e lib/wiki/zip.js paketler). Tarayıcıda çalışır ama saf mantıktır; Node'da test edilir.
   Yedek yalnızca yazarlar içindir: DOĞRU CEVAPLAR işaretli yazılır (kağıda basılan veya paylaşılan yedek personele verilmemelidir).
   Atamalar, test sonuçları ve ilerleme yedeğe girmez (2. ve 3. aşama verisi; kişisel veri taşır). */
import { GROUPS } from '../util.js';
import { IMAGE_PATH_RE, imagePaths } from '../wiki/blocks.js';
import { tarih, tarihSaat } from '../wiki/date.js';
import { MAX_BACKUP_BYTES, escapeHtml, belge, blokHtml } from '../wiki/export.js';
import { programAdi } from './ozet.js';

const MB = 1024 * 1024;
const mb = (bayt) => Math.round((bayt / MB) * 10) / 10;
const e = escapeHtml;

// Arşivdekiler sona, kendi içinde sort_order sırasıyla
const siraliBolum = (a, b) => (!!a.archived_at - !!b.archived_at) || (a.sort_order - b.sort_order) || String(a.title).localeCompare(String(b.title), 'tr');
const siraliSoru = (a, b) => (a.sort_order - b.sort_order) || 0;

function durum(bolum, taslakVar) {
  if (bolum.archived_at) return 'Arşivde';
  if (!bolum.published_at) return 'Taslak';
  return taslakVar ? 'Yayında, değişiklik var' : 'Yayında';
}

// Canlı satırı ve taslak öğesini aynı biçime getirir: { text, options, correct, test_only, archived }
const canliSoru = (q) => ({ text: q.body, options: q.options, correct: q.correct_option, test_only: q.test_only, archived: !!q.archived_at });
const taslakSoru = (q) => ({ text: q.text, options: q.options, correct: q.correct, test_only: q.test_only, archived: false });

function soruHtml(q, n) {
  const etiket = [q.test_only ? 'Yalnızca testte' : '', q.archived ? 'Arşivde' : ''].filter(Boolean);
  const secenekler = (Array.isArray(q.options) ? q.options : []).map((o) => `<li>${e(o.text)}${o.id === q.correct ? ' <b>✓ Doğru</b>' : ''}</li>`);
  return `<div class="soru"><p><b>Soru ${n}.</b> ${e(q.text) || '<i>(metin yok)</i>'}${etiket.length ? ` <span class="meta">[${etiket.map(e).join(', ')}]</span>` : ''}</p>\n`
    + (secenekler.length ? `<ol type="A">\n${secenekler.join('\n')}\n</ol>` : '<p class="meta">Seçenek yok.</p>') + '</div>';
}

// ders: { title, blocks, questions: [{text, options, correct, test_only, archived}], archived }
function dersHtml(ders, n, photoHref) {
  const bloklar = (Array.isArray(ders.blocks) ? ders.blocks : []).map((b) => blokHtml(b, photoHref)).filter(Boolean).join('\n');
  const sorular = ders.questions.map((q, i) => soruHtml(q, i + 1)).join('\n');
  return `<h2>Ders ${n}: ${e(ders.title)}${ders.archived ? ' <span class="meta">(Arşivde)</span>' : ''}</h2>\n${bloklar}\n`
    + (sorular ? `<h3>Sorular</h3>\n${sorular}` : '<p class="meta">Soru yok.</p>');
}

function indexHtml(programs, sections, exportedAt) {
  const satir = (p) => {
    const n = sections.filter((s) => s.program_id === p.id && !s.archived_at).length;
    return `<li><a href="programlar/${e(p.id)}.html">${e(programAdi(p))}</a> <span class="meta">(${n} bölüm)</span></li>`;
  };
  const liste = (baslik, l) => (l.length ? `<h2>${e(baslik)}</h2>\n<ul>\n${l.map(satir).join('\n')}\n</ul>` : '');
  const sirali = (l) => l.slice().sort((a, b) => programAdi(a).localeCompare(programAdi(b), 'tr'));
  const parcalar = [liste('Programlar', sirali(programs.filter((p) => !p.archived_at))), liste('Arşiv', sirali(programs.filter((p) => p.archived_at)))];
  return belge('Eğitim yedeği', `<h1>Eğitim</h1>\n<p class="meta">Yedek tarihi: ${e(tarih(exportedAt))}. Tüm içerik ve ham veri veri.json dosyasındadır. Doğru cevaplar işaretlidir; bu yedeği personele vermeyin.</p>\n${parcalar.filter(Boolean).join('\n')}`);
}

function programHtml(p, sections, drafts) {
  const taslakli = new Set(drafts.map((d) => d.section_id));
  const liste = sections.filter((s) => s.program_id === p.id).sort(siraliBolum);
  const govde = liste.length
    ? `<h2>İçindekiler</h2>\n<ol>\n${liste.map((s) => `<li><a href="../bolumler/${e(s.id)}.html">${e(s.title)}</a> <span class="meta">— ${e(durum(s, taslakli.has(s.id)))} · ${e(s.target_days)} gün · test ${e(s.test_size)} soru</span></li>`).join('\n')}\n</ol>`
    : '<p class="meta">Bölüm yok.</p>';
  return belge(programAdi(p), `<p class="meta"><a href="../index.html">← İçindekiler</a></p>\n<h1>${e(programAdi(p))}</h1>\n<p class="meta">Pozisyon: ${e(GROUPS[p.user_group]?.label ?? p.user_group)} · Oluşturulma: ${e(tarih(p.created_at))}${p.archived_at ? ' · Arşivde' : ''}</p>\n${govde}`);
}

// Düzenli eğitim: aralık doluysa (1-60 ay) "Hedef süre" satırına eklenir; boş veya eski satırda (alan yok) hiçbir şey yazılmaz.
const tekrarAraligi = (s) => (Number.isInteger(s.repeat_months) && s.repeat_months > 0 ? ` · Tekrar aralığı: ${e(s.repeat_months)} ay` : '');

function bolumHtml(s, dersler, taslakVar, photoHref) {
  const govde = dersler.length ? dersler.map((d, i) => dersHtml(d, i + 1, photoHref)).join('\n') : '<p>Yayınlanmış içerik yok.</p>';
  const taslakBag = taslakVar ? `\n<p class="meta"><a href="../taslaklar/${e(s.id)}.html">Taslağı aç (yayınlanmamış değişiklikler)</a></p>` : '';
  return belge(s.title, `<p class="meta"><a href="../programlar/${e(s.program_id)}.html">← Program</a></p>\n<h1>${e(s.title)}</h1>\n<p class="meta">Durum: ${e(durum(s, taslakVar))}</p>\n<p class="meta">Hedef süre: ${e(s.target_days)} gün · Test: ${e(s.test_size)} soru${tekrarAraligi(s)}</p>${taslakBag}\n${govde}`);
}

function taslakHtml(d, photoHref) {
  const b = d.body && typeof d.body === 'object' ? d.body : {};
  const dersler = (Array.isArray(b.subsections) ? b.subsections : []).map((s) => ({
    title: s.title, blocks: s.blocks, archived: false, questions: (Array.isArray(s.questions) ? s.questions : []).map(taslakSoru),
  }));
  const govde = dersler.length ? dersler.map((x, i) => dersHtml(x, i + 1, photoHref)).join('\n') : '<p class="meta">Taslakta ders yok.</p>';
  return belge(`${b.title || ''} (taslak)`, `<p class="meta"><a href="../bolumler/${e(d.section_id)}.html">← Bölüm</a></p>\n<h1>${e(b.title)}</h1>\n<p class="meta">Taslak (henüz yayınlanmamış değişiklikler) · Son kayıt: ${e(tarihSaat(d.updated_at))}</p>\n<p class="meta">Hedef süre: ${e(b.target_days)} gün · Test: ${e(b.test_size)} soru</p>\n${govde}`);
}

// photos: Map<yol, Uint8Array>. → [{ name, data: Uint8Array }]
// İçeriği: veri.json, index.html, programlar/<id>.html, bolumler/<id>.html, taslaklar/<bölüm id>.html, foto/<yol>.
// Yalnızca derslerde veya taslaklarda kullanılan fotoğraflar girer. Her fotoğraf yolu IMAGE_PATH_RE'ye uymalı (ZIP içinde ../ ile
// dışarı yazılamaz); uymazsa, eksikse veya toplam boyut aşılırsa hata fırlatır.
export function buildEgitimExportFiles({ programs, sections, subsections, questions, drafts, photos, exportedAt, maxBytes = MAX_BACKUP_BYTES }) {
  const enc = new TextEncoder();
  const yollar = [];
  const ekle = (bloklar) => { for (const y of imagePaths(bloklar)) if (!yollar.includes(y)) yollar.push(y); };
  for (const s of subsections) ekle(s.blocks);
  for (const d of drafts) {
    for (const s of Array.isArray(d.body?.subsections) ? d.body.subsections : []) ekle(s.blocks);
  }
  let toplam = 0;
  for (const y of yollar) {
    if (!IMAGE_PATH_RE.test(y)) throw new Error(`Geçersiz fotoğraf yolu: ${y}`);
    const veri = photos.get(y);
    if (!veri) throw new Error(`Fotoğraf eksik: ${y}`);
    toplam += veri.length;
  }
  if (toplam > maxBytes) throw new Error(`Yedek tarayıcı belleğine sığmayacak kadar büyük (${mb(toplam)} MB; sınır ${mb(maxBytes)} MB).`);

  const dosyalar = [
    { name: 'veri.json', data: enc.encode(JSON.stringify({ surum: 1, disa_aktarma: exportedAt, programlar: programs, bolumler: sections, alt_bolumler: subsections, sorular: questions, taslaklar: drafts }, null, 2)) },
    { name: 'index.html', data: enc.encode(indexHtml(programs, sections, exportedAt)) },
  ];
  const foto = (y) => `../foto/${y}`;
  for (const p of programs) dosyalar.push({ name: `programlar/${p.id}.html`, data: enc.encode(programHtml(p, sections, drafts)) });
  for (const s of sections) {
    const dersler = subsections.filter((x) => x.section_id === s.id).sort(siraliBolum).map((x) => ({
      title: x.title, blocks: x.blocks, archived: !!x.archived_at,
      questions: questions.filter((q) => q.subsection_id === x.id).sort(siraliSoru).map(canliSoru),
    }));
    const taslakVar = drafts.some((d) => d.section_id === s.id);
    dosyalar.push({ name: `bolumler/${s.id}.html`, data: enc.encode(bolumHtml(s, dersler, taslakVar, foto)) });
  }
  for (const d of drafts) dosyalar.push({ name: `taslaklar/${d.section_id}.html`, data: enc.encode(taslakHtml(d, foto)) });
  for (const y of yollar) dosyalar.push({ name: `foto/${y}`, data: photos.get(y) });
  return dosyalar;
}
