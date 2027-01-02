// Envanter hesabı (saf modül, Node'da test edilir).
import { addDays, monday, dateOf, zonedIso } from '../util.js';

// Hafta = malların kullanılacağı haftanın pazartesisi. Otomatik seçilmez: kullanıcı bu haftayı ya da sonrakini seçer
export const haftaSecenekleri = today => [monday(today), addDays(monday(today), 7)];
// Seçenek dışında kalıp teslim bekleyen talebi olan haftalar (listeden seçilip iptal edilebilsin)
export const eskiBekleyenHaftalar = (talepler, secenekler) =>
  [...new Set(talepler.filter(t => !t.teslim_at && !secenekler.includes(t.hafta)).map(t => t.hafta))].sort().reverse();

// Haftanın beklenen girişi (yetişkin + çocuk). Liste yoksa null: 0 sayılmaz, elle istenir
export function beklenenGiris(rows, hafta) {
  if (!rows.length) return null;
  const son = addDays(hafta, 6);
  return rows.filter(r => r.arrival >= hafta && r.arrival <= son)
    .reduce((n, r) => n + (r.adults || 0) + (r.children || 0), 0);
}

// Paket katına yukarı yuvarlar; sıfırın altı 0
export const paketeYuvarla = (n, paket) => n > 0 ? Math.ceil(n / paket - 1e-9) * paket + 0 : 0; // + 0: -0 olmasın // 1e-9: ondalıklı kişi başı adedin kayan nokta fazlası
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

// Ürünün sayım satırları; ürünü artık saymayan departmanınki alınmaz
export const urunSatirlari = (satirlar, urun) => satirlar.filter(s => s.urun_id === urun.id && urun.ekipler.includes(s.ekip));

// Ürün başına eldeki toplam: yalnız ürünü sayan departmanların satırları
export const sayanEldeki = (urunler, satirlar) => toplamEldeki(urunler.flatMap(u => urunSatirlari(satirlar, u)));

// Ürünün toplam sayımı; sayan departmanlardan birinin sayımı yoksa null
export function tamToplam(satirlar, urun) {
  const kendi = urunSatirlari(satirlar, urun);
  if (!urun.ekipler.every(e => kendi.some(s => s.ekip === e))) return null;
  return toplamEldeki(kendi).get(urun.id);
}

// O hafta içinde (otel saatiyle, teslim tarihine göre) teslim alınan haftalık + ek taleplerde ürün başına gelen adet.
// Talebin ait olduğu hafta değil teslim günü sayılır: geciken teslim, geldiği haftaya yazılır
export function gelenToplam(talepler, hafta) {
  return toplamEldeki(talepler.filter(t => t.teslim_at && monday(dateOf(t.teslim_at)) === hafta)
    .flatMap(t => t.env_talep_satir.map(s => ({ urun_id: s.urun_id, adet: s.gelen || 0 }))));
}

// Geçmiş'te W haftası için okunacak talepler (PostgREST or filtresi): W-1 ve W haftasının talepleri
// (teslim bekleyenler dahil) ile bu iki hafta içinde teslim alınan daha eski talepler
export const talepFiltresi = hafta => {
  const once = addDays(hafta, -7);
  return `hafta.in.(${once},${hafta}),and(teslim_at.gte.${zonedIso(once, '00:00')},teslim_at.lt.${zonedIso(addDays(hafta, 7), '00:00')})`;
};

// W haftasının satırındaki tüketim = W-1 sayımı + W-1 haftasında gelen - W sayımı.
// W-1'de ürünü içeren bir talep henüz teslim alınmadıysa veri eksiktir: null
export function haftaTuketimi(urun, { hafta, onceki, simdi, talepler }) {
  const once = addDays(hafta, -7);
  if (talepler.some(t => t.hafta === once && !t.teslim_at && t.env_talep_satir.some(s => s.urun_id === urun.id))) return null;
  return tuketim(tamToplam(onceki, urun), gelenToplam(talepler, once).get(urun.id) || 0, tamToplam(simdi, urun));
}

// Sayımını kaydetmiş bir departmanın, sayması gerektiği halde satırı olmayan ürünler (ürün sayımdan sonra eklenmiş olabilir)
export const sayimdaEksik = (urunler, sayimlar, satirlar) => urunler.map(urun => ({
  urun,
  ekipler: urun.ekipler.filter(e => sayimlar.some(s => s.ekip === e) && !satirlar.some(s => s.urun_id === urun.id && s.ekip === e))
})).filter(x => x.ekipler.length);
