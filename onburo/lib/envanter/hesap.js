// Envanter hesabı (saf modül, Node'da test edilir).
import { addDays, monday } from '../util.js';

// Hafta = malların kullanılacağı haftanın pazartesisi: pazar sayımı gelecek haftaya, pazartesi aynı haftaya yazılır
export const envHafta = today => monday(addDays(today, 1));

// Haftanın beklenen girişi (yetişkin + çocuk). Liste yoksa null: 0 sayılmaz, elle istenir
export function beklenenGiris(rows, hafta) {
  if (!rows.length) return null;
  const son = addDays(hafta, 6);
  return rows.filter(r => r.arrival >= hafta && r.arrival <= son)
    .reduce((n, r) => n + (r.adults || 0) + (r.children || 0), 0);
}

// Paket katına yukarı yuvarlar; sıfırın altı 0
export const paketeYuvarla = (n, paket) => n > 0 ? Math.ceil(n / paket - 1e-9) * paket : 0; // 1e-9: ondalıklı kişi başı adedin kayan nokta fazlası
export const paketKati = (n, paket) => n % paket === 0;

// Departman sayımlarını ürün başına toplar
export function toplamEldeki(satirlar) {
  const m = new Map();
  for (const s of satirlar) m.set(s.urun_id, (m.get(s.urun_id) || 0) + s.adet);
  return m;
}

// Önerilen talep miktarı. Yoğunluk ürününde beklenen giriş bilinmiyorsa null
export function oneri(urun, { eldeki, giris, pay }) {
  if (urun.tur === 'sabit') return eldeki <= urun.minimum ? paketeYuvarla(urun.talep_miktari, urun.paket) : 0;
  if (giris === null) return null;
  return paketeYuvarla((giris + pay) * urun.kisi_basi + urun.minimum - eldeki, urun.paket);
}

// Tüketim = önceki sayım + arada teslim alınan - yeni sayım. Sayımlardan biri yoksa null
export const tuketim = (oncekiToplam, oncekiGelen, simdiToplam) =>
  oncekiToplam === null || simdiToplam === null ? null : oncekiToplam + oncekiGelen - simdiToplam;
