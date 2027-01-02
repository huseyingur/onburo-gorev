/* Eğitim (personel tarafı) bölüm durumu etiketleri, kalan gün metni ve sıradaki adım. Saf fonksiyonlar, Node'da test edilir.
   Durum veritabanında türetilir (egitim_benim: tamamlandi | mentor_bekliyor | devam | kilitli | hazirlaniyor); "geciken" ayrı bir durum
   değil, devam eden bölümün süresinin geçmiş olmasıdır. ton: .badge sınıfı (globals.css). */
import { egitimHref } from './route.js';

export const BOLUM_DURUMU = {
  tamamlandi: { etiket: 'Tamamlandı', ton: 'is-ok' },
  devam: { etiket: 'Devam ediyor', ton: 'is-info' },
  mentor_bekliyor: { etiket: 'Mentor onayı bekleniyor', ton: 'is-new' },
  kilitli: { etiket: 'Kilitli', ton: '' },
  hazirlaniyor: { etiket: 'Sonraki bölüm hazırlanıyor', ton: '' },
  geciken: { etiket: 'Geciken', ton: 'is-late' },
};

// Rapor satırı durumları (egitim_rapor / egitim_durum_hesapla). Bölüm durumlarından farkı: "geciken" ayrı bir durumdur, "başlamadı" (bölüm tarihi gelmemiş)
// vardır. Bilinmeyen durum "Başlamadı" gibi gösterilir.
export const RAPOR_DURUMU = {
  mentor_bekliyor: { etiket: 'Mentor onayı bekleniyor', ton: 'is-new' },
  geciken: { etiket: 'Geciken', ton: 'is-late' },
  devam: { etiket: 'Devam ediyor', ton: 'is-info' },
  baslamadi: { etiket: 'Başlamadı', ton: '' },
  hazirlaniyor: { etiket: 'Sonraki bölüm hazırlanıyor', ton: '' },
  tamamlandi: { etiket: 'Tamamlandı', ton: 'is-ok' },
};

export function raporDurumu(durum) {
  const anahtar = typeof durum === 'string' && Object.hasOwn(RAPOR_DURUMU, durum) ? durum : 'baslamadi';
  return { anahtar, ...RAPOR_DURUMU[anahtar] };
}

// bolum: egitim_benim().bolumler öğesi → { anahtar, etiket, ton }. Bilinmeyen veya eksik durum "kilitli" gibi gösterilir.
// Yalnızca devam eden bölüm geciken olur: testi geçmiş, mentor onayı bekleyen bölüm süresi geçse de geciken sayılmaz.
export function bolumDurumu(bolum) {
  const d = bolum && typeof bolum.durum === 'string' ? bolum.durum : '';
  const anahtar = d === 'devam' && bolum.geciken ? 'geciken' : Object.hasOwn(BOLUM_DURUMU, d) && d !== 'geciken' ? d : 'kilitli';
  return { anahtar, ...BOLUM_DURUMU[anahtar] };
}

// "3 gün kaldı", "Bugün son gün", "1 gün gecikti". kalan: hedef tarih - bugün (gün; geçmişse eksi); sayı değilse ''.
export function kalanGunMetni(kalan, geciken) {
  if (typeof kalan !== 'number' || !Number.isFinite(kalan)) return '';
  if (geciken) return `${kalan < 0 ? -kalan : 1} gün gecikti`; // süresi geçmiş ama sayı tutarsızsa en az 1 gün
  if (kalan === 0) return 'Bugün son gün';
  return `${kalan} gün kaldı`;
}

// Bölüm kartındaki ana düğme: { metin, href }. href null ise düğme yoktur (yalnızca bilgi).
export function siradakiAdim(bolum) {
  const kimlik = bolum && typeof bolum.id === 'string' ? bolum.id : null;
  const durum = bolum && typeof bolum.durum === 'string' ? bolum.durum : '';
  const git = (metin, href) => ({ metin, href: kimlik ? href(kimlik) : null });
  if (durum === 'devam') {
    const n = Number.isInteger(bolum.alt_bolum_sayisi) ? bolum.alt_bolum_sayisi : null;
    const bitti = Number.isInteger(bolum.tamamlanan) ? bolum.tamamlanan : 0;
    if (n !== null && n > 0 && bitti >= n) return git('Bölüm testine başla', egitimHref.test);
    return git(n !== null && bitti === 0 ? 'Derse başla' : 'Derse devam et', egitimHref.bolum);
  }
  if (durum === 'mentor_bekliyor') return git('Mentor onayı bekleniyor', egitimHref.bolum);
  if (durum === 'tamamlandi') return git('Gözden geçir', egitimHref.bolum);
  if (durum === 'hazirlaniyor') return { metin: 'Sonraki bölüm hazırlanıyor', href: null };
  return { metin: 'Henüz açılmadı', href: null };
}

// Menüde "Eğitim" görünsün mü: Yönetici / Manager, atanmış eğitimi olan (iptal edilmiş hariç), mentorluk yaptığı personeli olan veya tekrar eğitimi
// (yaklaşan, dolan, "tekrar okunmalı" ya da başlamış) olan kişi. Kort grubu bu işlevden bağımsız olarak menüyü görmez.
// benim: egitim_benim() sonucu (null olabilir); mentorListesi: egitim_mentor_listesi() sonucu; tekrarlar: egitim_tekrarlarim() sonucu.
export function menuGorunur({ isAdmin = false, benim = null, mentorListesi = null, tekrarlar = null } = {}) {
  if (isAdmin) return true;
  if (benim && typeof benim === 'object' && benim.durum !== 'iptal') return true;
  if (Array.isArray(tekrarlar) && tekrarlar.length > 0) return true;
  return Array.isArray(mentorListesi) && mentorListesi.length > 0;
}

// Bölüm testinin geçme notu; veritabanındaki egitim_test_gonder ile aynı (test/egitim-durum.test.mjs karşılaştırır). Yalnızca ekran metinleri içindir:
// geçti / kaldı kararını veritabanı verir.
export const GECME_NOTU = 80;
