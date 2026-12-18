/* Bilgi Merkezi: Türkçe harf eşitleme ve arama (saf fonksiyonlar, Node'da test edilir).
   "IŞIK", "ışık", "İŞLEM", "islem" aynı sonucu verir; ayrışık (birleştirici işaretli) harfler ve â î û da. */
import { pageText } from './blocks.js';
import { categoryIndex } from './categories.js';

const HARITA = {
  İ: 'i', I: 'i', ı: 'i', Ş: 's', ş: 's', Ğ: 'g', ğ: 'g', Ü: 'u', ü: 'u', Ö: 'o', ö: 'o', Ç: 'c', ç: 'c',
  Â: 'a', â: 'a', Î: 'i', î: 'i', Û: 'u', û: 'u',
};
const HARF_RE = /[İIıŞşĞğÜüÖöÇçÂâÎîÛû]/g;

// Harf harf eşitleme: NFC'li girdide uzunluğu korur ('İ' tek karakter 'i' olur; toLowerCase 'i̇' (iki karakter) verirdi).
// Uzunluğun korunması önemlidir: eşleşme yeri, özgün (NFC'li) metinden özet keserken kullanılır.
export function foldChars(s) {
  return typeof s === 'string' ? s.replace(HARF_RE, (c) => HARITA[c]).toLowerCase() : '';
}

// Aranacak biçim: önce NFC (ayrışık harfler birleşir), harf eşitleme, boşluklar teke iner, kırpılır.
// SQL'deki norm_name ile aynı sonucu verir (â î û ayrıca sadeleşir).
export function fold(s) {
  return typeof s === 'string' ? foldChars(s.normalize('NFC')).replace(/\s+/g, ' ').trim() : '';
}

const OZET_UZUNLUK = 118; // başa ve sona "…" eklenince en çok 120 karakter

// Eşleşen en erken kelimenin yeri ve uzunluğu; yoksa yer -1.
function ilkYer(f, kelimeler) {
  let yer = -1;
  let uzun = 0;
  for (const k of kelimeler) {
    const j = f.indexOf(k);
    if (j !== -1 && (yer === -1 || j < yer)) { yer = j; uzun = k.length; }
  }
  return { yer, uzun };
}

// Özgün (NFC'li) metinden eşleşen yerin çevresini keser; baştaki ve sondaki yarım kelime atılır, eşleşen yer korunur.
// Önce gövdede, yoksa başlıkta arar.
function ozet(baslik, govde, b, g, kelimeler) {
  let kaynak = govde;
  let { yer: i, uzun } = ilkYer(g, kelimeler);
  if (i === -1) {
    kaynak = baslik;
    ({ yer: i, uzun } = ilkYer(b, kelimeler));
    if (i === -1) { i = 0; uzun = 0; }
  }
  let a = Math.max(0, i - 40);
  let z = Math.min(kaynak.length, a + OZET_UZUNLUK);
  if (a > 0 && /\S/.test(kaynak[a - 1])) { // başta yarım kelime
    const w = kaynak.slice(a, i).search(/\s/);
    if (w !== -1) a += w + 1;
  }
  if (z < kaynak.length && /\S/.test(kaynak[z])) { // sonda yarım kelime
    const w = kaynak.slice(i + uzun, z).search(/\s\S*$/);
    if (w !== -1) z = i + uzun + w;
  }
  let kesit = kaynak.slice(a, z);
  kesit = kesit.replace(/^[\uDC00-\uDFFF]/, '').replace(/[\uD800-\uDBFF]$/, ''); // yarım vekil çift
  kesit = kesit.replace(/\s+/g, ' ').trim();
  return (a > 0 ? '…' : '') + kesit + (z < kaynak.length ? '…' : '');
}

// Sayfalarda arar: tüm kelimeler geçmeli (VE). Puan: başlıkta geçen her kelime 3, gövdede geçen her kelime 1.
// Eşitlikte kategori sırası, sonra başlık. Sorgu 2 harften kısaysa [].  → [{ page, score, snippet }]
export function searchPages(pages, query, limit = 20) {
  if (!Array.isArray(pages)) return [];
  const q = fold(query);
  if (q.length < 2) return [];
  const kelimeler = [...new Set(q.split(' '))];
  const sonuc = [];
  for (const page of pages) {
    if (page === null || typeof page !== 'object') continue;
    const baslik = typeof page.title === 'string' ? page.title.normalize('NFC') : '';
    const govde = pageText({ blocks: page.blocks }).normalize('NFC');
    const b = foldChars(baslik);
    const g = foldChars(govde);
    let puan = 0;
    let hepsi = true;
    for (const k of kelimeler) {
      const basta = b.includes(k);
      const metinde = g.includes(k);
      if (!basta && !metinde) { hepsi = false; break; }
      puan += (basta ? 3 : 0) + (metinde ? 1 : 0);
    }
    if (hepsi) sonuc.push({ page, score: puan, snippet: ozet(baslik, govde, b, g, kelimeler) });
  }
  sonuc.sort((x, y) => (
    y.score - x.score
    || categoryIndex(x.page.category) - categoryIndex(y.page.category)
    || String(x.page.title || '').localeCompare(String(y.page.title || ''), 'tr')
  ));
  return sonuc.slice(0, Math.max(0, limit));
}
