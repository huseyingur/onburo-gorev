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

// Eşleşen en erken kelimenin yeri; yoksa -1.
function ilkYer(f, kelimeler) {
  let en = -1;
  for (const k of kelimeler) {
    const j = f.indexOf(k);
    if (j !== -1 && (en === -1 || j < en)) en = j;
  }
  return en;
}

// Özgün (NFC'li) metinden eşleşen yerin çevresini keser. Önce gövdede, yoksa başlıkta arar.
function ozet(baslik, govde, b, g, kelimeler) {
  let kaynak = govde;
  let i = ilkYer(g, kelimeler);
  if (i === -1) {
    kaynak = baslik;
    i = Math.max(0, ilkYer(b, kelimeler));
  }
  const bas = Math.max(0, i - 40);
  let kesit = kaynak.slice(bas, bas + OZET_UZUNLUK);
  kesit = kesit.replace(/^[\uDC00-\uDFFF]/, '').replace(/[\uD800-\uDBFF]$/, ''); // yarım vekil çift
  kesit = kesit.replace(/\s+/g, ' ').trim();
  return (bas > 0 ? '…' : '') + kesit + (bas + OZET_UZUNLUK < kaynak.length ? '…' : '');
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
