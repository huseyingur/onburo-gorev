/* Bilgi Merkezi yedeği: sayfaları okunabilir HTML'e ve veri.json'a çevirir (ZIP'e lib/wiki/zip.js paketler).
   Tarayıcıda çalışır ama saf mantıktır; Node'da test edilir. Bildirimler ve sürüm geçmişi yedeğe girmez. */
import { IMAGE_PATH_RE, imagePaths, safeVideoUrl } from './blocks.js';
import { WIKI_CATEGORIES, categoryLabel } from './categories.js';
import { tarih } from './date.js';

export const MAX_BACKUP_BYTES = 200 * 1024 * 1024; // ZIP tarayıcı belleğinde kurulur; fotoğrafların toplamı bunu aşarsa hata

const MB = 1024 * 1024;
const mb = (bayt) => Math.round((bayt / MB) * 10) / 10;

export function escapeHtml(s) {
  return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

const CSS = 'body{font:16px/1.5 system-ui,sans-serif;max-width:46rem;margin:0 auto;padding:1rem;color:#1a2230}'
  + 'h1{font-size:1.5rem}h2{font-size:1.2rem;margin-top:1.5rem}p{white-space:pre-wrap;overflow-wrap:anywhere}'
  + 'img{max-width:100%;height:auto}figcaption,.meta{color:#5b6573;font-size:.9rem}'
  + '.uyari{border:1px solid #f7c99b;border-left:6px solid #9a4207;background:#fff6ed;padding:.5rem 1rem;margin:1rem 0}'
  + 'a{color:#17408b}li{margin-bottom:.4rem}';

export const belge = (baslik, icerik) => `<!doctype html>\n<html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${escapeHtml(baslik)}</title><style>${CSS}</style></head><body>\n${icerik}\n</body></html>\n`;

export function blokHtml(b, photoHref) {
  if (!b || typeof b !== 'object') return '';
  switch (b.type) {
    case 'heading': return `<h2>${escapeHtml(b.text)}</h2>`;
    case 'text': return `<p>${escapeHtml(b.text)}</p>`;
    case 'steps': return `<ol>\n${(b.items || []).map((x) => `<li>${escapeHtml(x)}</li>`).join('\n')}\n</ol>`;
    case 'warning': return `<div class="uyari"><b>Dikkat</b><p>${escapeHtml(b.text)}</p></div>`;
    case 'image': return `<figure><img src="${escapeHtml(photoHref(b.path))}" alt="${escapeHtml(b.caption || '')}">${b.caption ? `<figcaption>${escapeHtml(b.caption)}</figcaption>` : ''}</figure>`;
    case 'video': {
      const href = safeVideoUrl(b.url);
      return href ? `<p><a href="${escapeHtml(href)}" target="_blank" rel="noopener noreferrer">Videoyu aç</a></p>` : '';
    }
    default: return '';
  }
}

// Tam HTML belgesi; photoHref(yol) fotoğrafın bu sayfadan göreli bağlantısını verir
export function pageToHtml(page, photoHref) {
  const govde = (Array.isArray(page.blocks) ? page.blocks : []).map((b) => blokHtml(b, photoHref)).filter(Boolean).join('\n');
  return belge(page.title, `<p class="meta"><a href="../index.html">← İçindekiler</a></p>\n<h1>${escapeHtml(page.title)}</h1>\n<p class="meta">${escapeHtml(categoryLabel(page.category))} · Son güncelleme: ${escapeHtml(tarih(page.updated_at || page.published_at))}</p>\n${govde}`);
}

const sirala = (a, b) => (a.sort_order - b.sort_order) || String(a.title).localeCompare(String(b.title), 'tr');

function indexHtml(pages, exportedAt) {
  const bolum = (baslik, liste) => (liste.length
    ? `<h2>${escapeHtml(baslik)}</h2>\n<ul>\n${liste.map((p) => `<li><a href="sayfalar/${escapeHtml(p.id)}.html">${escapeHtml(p.title)}</a></li>`).join('\n')}\n</ul>`
    : '');
  const yayinda = pages.filter((p) => !p.archived_at);
  const parcalar = WIKI_CATEGORIES.map((k) => bolum(k.label, yayinda.filter((p) => p.category === k.key).sort(sirala)));
  parcalar.push(bolum('Arşiv', pages.filter((p) => p.archived_at).sort(sirala)));
  return belge('Bilgi Merkezi yedeği', `<h1>Bilgi Merkezi</h1>\n<p class="meta">Yedek tarihi: ${escapeHtml(tarih(exportedAt))}. Tüm içerik ve ham veri veri.json dosyasındadır.</p>\n${parcalar.filter(Boolean).join('\n')}`);
}

// photos: Map<yol, Uint8Array>. → [{ name, data: Uint8Array }]; içeriği: veri.json, index.html, sayfalar/<id>.html, foto/<yol>.
// Her fotoğraf yolu IMAGE_PATH_RE'ye uymalı (ZIP içinde ../ ile dışarı yazılamaz); uymazsa, eksikse veya toplam boyut aşılırsa hata fırlatır.
export function buildExportFiles({ pages, drafts, photos, exportedAt, maxBytes = MAX_BACKUP_BYTES }) {
  const enc = new TextEncoder();
  const yollar = [];
  for (const kaynak of [pages, drafts]) {
    for (const k of kaynak) for (const y of imagePaths(k.blocks)) if (!yollar.includes(y)) yollar.push(y);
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
    { name: 'veri.json', data: enc.encode(JSON.stringify({ surum: 1, disa_aktarma: exportedAt, sayfalar: pages, taslaklar: drafts }, null, 2)) },
    { name: 'index.html', data: enc.encode(indexHtml(pages, exportedAt)) },
  ];
  const foto = (y) => `../foto/${y}`;
  for (const p of pages) dosyalar.push({ name: `sayfalar/${p.id}.html`, data: enc.encode(pageToHtml(p, foto)) });
  for (const y of yollar) dosyalar.push({ name: `foto/${y}`, data: photos.get(y) });
  return dosyalar;
}
