/* Eğitim 4. aşama (düzenli eğitim): ekran metinleri ve satır biçimleri. Saf fonksiyonlar, Node'da test edilir.
   Durum ve kalan gün veritabanında türetilir (egitim_tekrar_durumlari; kalan = vade − bugün, Europe/Nicosia günü); burada tarih hesabı yapılmaz,
   yalnızca gelen değerler metne çevrilir. ton: .badge sınıfı (globals.css). */
import { egitimHref } from './route.js';

export const TEKRAR_DURUMU = {
  guncel: { etiket: 'Güncel', ton: 'is-ok' },
  yaklasiyor: { etiket: 'Yaklaşıyor', ton: 'is-new' },
  doldu: { etiket: 'Süresi doldu', ton: 'is-late' },
  okunmali: { etiket: 'Tekrar okunmalı', ton: 'is-info' },
};

// durum: veritabanındaki 'guncel' | 'yaklasiyor' | 'doldu' | 'okunmali'. Bilinmeyen veya eksik durum "güncel" gösterilir (uyarı uydurulmaz).
export function tekrarDurumu(durum) {
  const anahtar = typeof durum === 'string' && Object.hasOwn(TEKRAR_DURUMU, durum) ? durum : 'guncel';
  return { anahtar, ...TEKRAR_DURUMU[anahtar] };
}

// "23 gün kaldı", "Bugün son gün", "5 gün geçti". kalan: vade − bugün (gün; geçmişse eksi); sayı değilse ''.
export function vadeMetni(kalan) {
  if (typeof kalan !== 'number' || !Number.isFinite(kalan)) return '';
  if (kalan === 0) return 'Bugün son gün';
  return kalan > 0 ? `${kalan} gün kaldı` : `${-kalan} gün geçti`;
}

// "YYYY-MM-DD" (düz tarih) ya da ISO zaman damgası → "GG.AA.YYYY". Zaman damgası tarayıcının değil Europe/Nicosia gününe göre çevrilir.
const DUZ_TARIH = /^(\d{4})-(\d{2})-(\d{2})$/;
export function trTarih(deger) {
  if (typeof deger !== 'string') return '';
  const d = DUZ_TARIH.exec(deger);
  if (d) {
    const gun = new Date(`${deger}T00:00:00Z`);
    // 2027-02-30 gibi var olmayan günler reddedilir (Date taşırır)
    return !Number.isNaN(gun.getTime()) && gun.toISOString().slice(0, 10) === deger ? `${d[3]}.${d[2]}.${d[1]}` : '';
  }
  if (!/^\d{4}-\d{2}-\d{2}T/.test(deger)) return '';
  const t = new Date(deger);
  if (Number.isNaN(t.getTime())) return '';
  const p = Object.fromEntries(new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Nicosia', year: 'numeric', month: '2-digit', day: '2-digit' })
    .formatToParts(t).map((x) => [x.type, x.value]));
  return `${p.day}.${p.month}.${p.year}`;
}

// egitim_tekrarlarim() öğesi → { baslik, durum, vade, not, dugme: { metin, href } }.
// Başlamamış tekrarda "Başla" düğmesinin adresi yoktur (ekran egitim_tekrar_basla çağırır); başlamış tekrarda "Devam et" tekrar sayfasına gider.
// not: yalnızca "tekrar okunmalı" notudur (düz metin; ekran onu HTML olarak yorumlamaz).
export function tekrarSatiri(oge) {
  const o = oge && typeof oge === 'object' ? oge : {};
  const kimlik = typeof o.assignment_id === 'string' && o.assignment_id ? o.assignment_id : null;
  return {
    baslik: typeof o.bolum_adi === 'string' ? o.bolum_adi : '',
    durum: tekrarDurumu(o.durum),
    vade: vadeMetni(o.kalan),
    not: typeof o.isaret_notu === 'string' ? o.isaret_notu : '',
    dugme: o.basladi === true && kimlik ? { metin: 'Devam et', href: egitimHref.tekrar(kimlik) } : { metin: 'Başla', href: null },
  };
}

// Düzenleyicideki "Tekrar aralığı (ay)" alanı: boş = aralık yok. 1–60 tam sayı; veritabanıyla aynı hata metni.
export const ARALIK_HATASI = 'Tekrar aralığı 1 ile 60 ay arasında olmalı.';
export function aralikGecerli(girdi) {
  const m = typeof girdi === 'number' ? String(girdi) : girdi === null || girdi === undefined ? '' : girdi;
  if (typeof m !== 'string') return { ok: false, ay: null, hata: ARALIK_HATASI };
  const k = m.trim();
  if (k === '') return { ok: true, ay: null, hata: '' };
  const ay = /^\d+$/.test(k) ? Number(k) : NaN;
  return ay >= 1 && ay <= 60 ? { ok: true, ay, hata: '' } : { ok: false, ay: null, hata: ARALIK_HATASI };
}

const SAYI = (n) => Number.isInteger(n) && n >= 0;

// egitim_tekrar_onizle() sonucu → kaydetmeden önce gösterilen cümle. Bozuk girdi ''.
// "tekrar okunmalı" yalnızca varsa eklenir (toplam tutsun); yoksa metin sadeleşir.
export function onizlemeMetni(o) {
  if (!o || typeof o !== 'object' || !SAYI(o.bitiren)) return '';
  if (o.bitiren === 0) return 'Bu bölümü bitirmiş kimse yok.';
  if (!SAYI(o.guncel) || !SAYI(o.yaklasan) || !SAYI(o.dolan)) return '';
  if (o.okunmali !== undefined && !SAYI(o.okunmali)) return '';
  const ek = o.okunmali ? `, tekrar okunmalı ${o.okunmali}` : '';
  return `Bölümü bitiren ${o.bitiren} kişi: güncel ${o.guncel}, yaklaşan ${o.yaklasan}, süresi dolan ${o.dolan}${ek}.`;
}

// "Tekrar okunmalı" onayında: kaç kişiye atanacağı (egitim_tekrar_onizle().bitiren ile aynı kitle).
export function isaretOnayMetni(sayi) {
  if (!SAYI(sayi)) return '';
  return sayi === 0 ? 'Bu bölümü bitirmiş kimse yok.' : `Bu bölümü bitirmiş ${sayi} kişiye atanacak.`;
}

// Tekrar testi geçilince: egitim_test_gonder().sonraki_tekrar (YYYY-MM-DD ya da null).
export function sonrakiTekrarMetni(tarih) {
  const t = trTarih(tarih);
  return t ? `Tekrar tamamlandı. Bir sonraki tekrar: ${t}` : 'Tekrar tamamlandı.';
}

// egitim_tekrar_raporu().kisiler öğesi → { ad, durum, vade, tarih, not, devam }. vade = kalan gün metni; tarih = vade günü.
export function raporKisiSatiri(kisi) {
  const k = kisi && typeof kisi === 'object' ? kisi : {};
  return {
    ad: typeof k.ad === 'string' && k.ad ? k.ad : '—',
    durum: tekrarDurumu(k.durum),
    vade: vadeMetni(k.kalan),
    tarih: trTarih(k.vade),
    not: typeof k.isaret_notu === 'string' ? k.isaret_notu : '',
    devam: k.devam === true,
  };
}

// egitim_tekrar_isaretleri satırı + { profil kimliği: ad } sözlüğü → işaret geçmişi satırı. Adı bulunamayan "—" olur.
export function isaretSatiri(isaret, adlar) {
  const i = isaret && typeof isaret === 'object' ? isaret : {};
  const ad = adlar && typeof adlar === 'object' && typeof i.marked_by === 'string' && Object.hasOwn(adlar, i.marked_by) ? adlar[i.marked_by] : null;
  return {
    tarih: trTarih(i.marked_at),
    not: typeof i.note === 'string' ? i.note : '',
    kim: typeof ad === 'string' && ad ? ad : '—',
    durum: i.cancelled_at ? 'Geri alındı' : 'Etkin',
  };
}
