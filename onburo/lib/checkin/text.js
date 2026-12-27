/* Check-in Kontrol: metin normalleştirme ve benzerlik. Saf fonksiyonlar (React/Supabase yok), Node'da test edilir. */

const TR = { 'İ': 'I', 'ı': 'I', 'Ş': 'S', 'ş': 'S', 'Ğ': 'G', 'ğ': 'G', 'Ü': 'U', 'ü': 'U', 'Ö': 'O', 'ö': 'O', 'Ç': 'C', 'ç': 'C' };
export const TITLES = new Set(['HANIM', 'BAY', 'BAYAN', 'MR', 'MRS', 'MS', 'MISS']);

// .normalize('NFC'): PDF'ten çıkan ayrışık (decomposed) Türkçe karakterleri (ör. "S" + görünmez inceltme işareti)
// tek parça karaktere ("Ş") birleştirir; aksi halde aşağıdaki TR map bu karakterleri yakalayamaz.
export const norm = s => String(s ?? '').normalize('NFC').replace(/[İıŞşĞğÜüÖöÇç]/g, ch => TR[ch]).toUpperCase().trim();
export const key = s => norm(s).replace(/[^A-Z0-9]/g, '');
// İsim anahtarı: unvanlar atılır, tokenlar alfabetik sıralanır (AD/SOYAD sırası fark etmez)
export const nameTokens = n => norm(n).replace(/-/g, ' ').split(/\s+/).filter(t => t && !TITLES.has(t));
export const nameKey = n => nameTokens(n).slice().sort().join(' ');

/* "1.234,50" / "1,234.50" / "1234,5" -> sayı */
export function num(s) {
  s = String(s).trim();
  if (s.includes(',') && s.includes('.')) s = s.lastIndexOf(',') > s.lastIndexOf('.') ? s.replace(/\./g, '').replace(',', '.') : s.replace(/,/g, '');
  else if (s.includes(',')) s = s.replace(',', '.');
  return Number(s);
}

/* Python difflib.SequenceMatcher(None, a, b).ratio() ile aynı sonuç (Ratcliff/Obershelp; kısa metinlerde otomatik "junk" yok). */
function longest(a, b, alo, ahi, blo, bhi) {
  let bi = alo, bj = blo, bk = 0, prev = new Array(bhi - blo + 1).fill(0);
  for (let i = alo; i < ahi; i++) {
    const cur = new Array(bhi - blo + 1).fill(0);
    for (let j = blo; j < bhi; j++) {
      if (a[i] !== b[j]) continue;
      const k = cur[j - blo] = (j > blo ? prev[j - blo - 1] : 0) + 1;
      if (k > bk) { bi = i - k + 1; bj = j - k + 1; bk = k; }
    }
    prev = cur;
  }
  return [bi, bj, bk];
}
function matched(a, b, alo, ahi, blo, bhi) {
  if (alo >= ahi || blo >= bhi) return 0;
  const [i, j, k] = longest(a, b, alo, ahi, blo, bhi);
  if (!k) return 0;
  return k + matched(a, b, alo, i, blo, j) + matched(a, b, i + k, ahi, j + k, bhi);
}
export function ratio(a, b) {
  const t = a.length + b.length;
  return t ? (2 * matched(a, b, 0, a.length, 0, b.length)) / t : 1;
}
