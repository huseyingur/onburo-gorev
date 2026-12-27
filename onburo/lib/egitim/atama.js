/* Eğitim 2. aşama: mentor ve atama ekranlarının saf mantığı (Node'da test edilir). Ekranlar bu listeleri ve metinleri gösterir;
   asıl denetim (kim mentor olabilir, program ve ilk bölüm, açık atama) veritabanındaki işlevlerdedir, buradaki süzme yalnızca seçim
   listelerini makul tutar. */
import { GROUPS, fmtD } from '../util.js';
import { EGITIM_GRUPLARI } from './taslak.js';
import { bolumDurumu, kalanGunMetni } from './durum.js';
import { programAdi } from './ozet.js';

// migration_v77.sql: egitim_mentor_olabilir ile aynı gruplar (test/egitim-atama.test.mjs karşılaştırır)
export const MENTOR_GRUPLARI = ['supervisor', 'shift_leader', 'admin', 'manager'];

const grupAdi = (g) => GROUPS[g]?.label ?? '';
const liste = (x) => (Array.isArray(x) ? x : []);
const adSirasi = (a, b) => String(a.ad).localeCompare(String(b.ad), 'tr') || String(a.id).localeCompare(String(b.id));
const kisiOzeti = (p) => ({ id: p.id, ad: p.full_name || '', grup: p.user_group, grupAdi: grupAdi(p.user_group) });

// Mentor veya yedek mentor olabilecek aktif kişiler (ada göre). haric: seçilemeyecek kimlikler (kişinin kendisi, asıl mentor).
export function mentorAdaylari(people, { haric = [] } = {}) {
  const yok = new Set(liste(haric).filter(Boolean));
  return liste(people)
    .filter((p) => p && p.active && MENTOR_GRUPLARI.includes(p.user_group) && !yok.has(p.id))
    .map(kisiOzeti).sort(adSirasi);
}

// Eğitim ataması yapılabilecek kişiler: programı olabilen pozisyondan, aktif ve açık ataması olmayan. atamalar: egitim_assignments satırları.
export function atanabilirKisiler(people, atamalar) {
  const acik = new Set(liste(atamalar).filter((a) => a && !a.closed_at).map((a) => a.profile_id));
  const gruplar = new Set(EGITIM_GRUPLARI.map((g) => g.key));
  return liste(people)
    .filter((p) => p && p.active && gruplar.has(p.user_group) && !acik.has(p.id))
    .map(kisiOzeti).sort(adSirasi);
}

// "Bir pozisyonun tümüne ata" önizlemesi: o pozisyonda kaç kişi atanır, kaç kişi atlanır (pasif veya açık ataması olan). egitim_toplu_ata ile aynı kural.
export function topluOnizleme(people, atamalar, grup) {
  const acik = new Set(liste(atamalar).filter((a) => a && !a.closed_at).map((a) => a.profile_id));
  const hepsi = liste(people).filter((p) => p && p.user_group === grup);
  const atanacak = hepsi.filter((p) => p.active && !acik.has(p.id)).length;
  return { atanacak, atlanacak: hepsi.length - atanacak };
}

// Bir pozisyon için atama yapılabilir mi: arşivsiz program var ve ilk bölümü (sıra, kimlik) yayınlanmış. Veritabanı kuralının aynısı;
// { hazir, neden, ad }. neden boşsa hazırdır.
export function programDurumu(grup, programs, sections) {
  const p = liste(programs).find((x) => x && x.user_group === grup && !x.archived_at);
  if (!p) return { hazir: false, neden: 'Bu pozisyon için program yok.', ad: '' };
  const ilk = liste(sections)
    .filter((s) => s && s.program_id === p.id && !s.archived_at)
    .sort((a, b) => (a.sort_order - b.sort_order) || String(a.id).localeCompare(String(b.id)))[0];
  if (!ilk || !ilk.published_at) return { hazir: false, neden: 'Programın ilk bölümü yayınlanmadan atama yapılamaz.', ad: programAdi(p) };
  return { hazir: true, neden: '', ad: programAdi(p) };
}

// egitim_mentor_tamam sonucu → mentora gösterilen ileti
export function mentorSonucMetni(sonuc) {
  if (sonuc === 'acildi') return 'Sonraki bölüm açıldı';
  if (sonuc === 'hazirlaniyor') return 'Sonraki bölüm hazırlanıyor';
  if (sonuc === 'tamamlandi') return 'Program tamamlandı';
  return 'Onaylandı';
}

// egitim_toplu_ata sonucu → { ozet, atlanan: [{ id, ad, neden }] }
export function topluSonuc(r) {
  const n = r && Number.isInteger(r.atanan) ? r.atanan : 0;
  const atlanan = liste(r && r.atlanan).map((x) => ({ id: x?.id ?? '', ad: x?.ad ?? '', neden: x?.neden ?? '' }));
  const k = atlanan.length;
  let ozet;
  if (n > 0) ozet = `${n} kişiye atandı${k ? `, ${k} kişi atlandı` : ''}.`;
  else ozet = k ? `Kimse atanmadı, ${k} kişi atlandı.` : 'Atanacak kişi bulunamadı.';
  return { ozet, atlanan };
}

// iki ISO tarih (YYYY-MM-DD) arasındaki gün sayısı (son - bas); geçersizse null
export function gunFarki(bas, son) {
  const t = (s) => (typeof s === 'string' && /^\d{4}-\d{2}-\d{2}$/.test(s) ? Date.parse(`${s}T00:00:00Z`) : NaN);
  const a = t(bas); const b = t(son);
  return Number.isNaN(a) || Number.isNaN(b) ? null : Math.round((b - a) / 86400000);
}

// egitim_mentor_listesi öğesi → mentor ekranında gösterilecek satır. bugun: Nicosia saatiyle bugünün ISO tarihi.
// Yalnızca testi geçip onay bekleyen bölümde "Tamam" vardır.
export function mentorSatiri(x, bugun) {
  const o = x && typeof x === 'object' ? x : {};
  const durum = bolumDurumu({ durum: o.durum, geciken: !!o.geciken });
  const devam = o.durum === 'devam';
  const kalan = devam && o.due_on ? gunFarki(bugun, o.due_on) : null;
  const puan = Number.isFinite(o.puan) ? o.puan : null;
  return {
    id: o.assignment_id ?? '',
    kisiId: o.kisi?.id ?? '',
    ad: o.kisi?.ad ?? '',
    grupAdi: grupAdi(o.kisi?.grup),
    bolumId: o.bolum?.id ?? '',
    bolumBaslik: o.bolum?.baslik ?? '',
    durum,
    puanMetni: puan === null ? '' : `${o.durum === 'mentor_bekliyor' || o.durum === 'tamamlandi' ? 'Test puanı' : 'Son test puanı'}: ${puan}`,
    hedefMetni: devam && o.due_on ? `Hedef: ${fmtD(o.due_on)} · ${kalanGunMetni(kalan ?? 0, !!o.geciken)}` : '',
    tamamVar: o.durum === 'mentor_bekliyor' && !!o.assignment_id && !!o.bolum?.id,
    uyari: o.mentor_yok ? 'Mentor ve yedek mentor yok; onayı yalnızca Yönetici ve Manager verir.' : '',
  };
}

const ATAMA_DURUMU = {
  acik: { anahtar: 'acik', etiket: 'Devam ediyor', ton: 'is-info' },
  tamamlandi: { anahtar: 'tamamlandi', etiket: 'Tamamlandı', ton: 'is-ok' },
  iptal: { anahtar: 'iptal', etiket: 'Kapatıldı', ton: '' },
};

// egitim_assignments satırı → atama tablosu satırı. Açık atamada mentor değiştirme ve kapatma vardır (islemVar).
export function atamaSatiri(a, people, programs) {
  const kisi = liste(people).find((p) => p.id === a.profile_id);
  const ad = (id) => liste(people).find((p) => p.id === id)?.full_name ?? '';
  const prog = liste(programs).find((p) => p.id === a.program_id);
  const durum = !a.closed_at ? ATAMA_DURUMU.acik : a.closed_reason === 'tamamlandi' ? ATAMA_DURUMU.tamamlandi : ATAMA_DURUMU.iptal;
  return {
    id: a.id,
    kisiId: a.profile_id,
    ad: kisi ? kisi.full_name : 'Bilinmeyen kişi',
    grupAdi: kisi ? grupAdi(kisi.user_group) : '',
    programAdi: prog ? programAdi(prog) : '',
    mentorId: a.mentor_id ?? null,
    yedekId: a.backup_mentor_id ?? null,
    mentorAd: a.mentor_id ? ad(a.mentor_id) : '',
    yedekAd: a.backup_mentor_id ? ad(a.backup_mentor_id) : '',
    baslangic: a.start_date,
    durum,
    islemVar: !a.closed_at,
  };
}
