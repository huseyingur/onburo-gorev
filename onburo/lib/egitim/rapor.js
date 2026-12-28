/* Eğitim 3. aşama: ilerleme raporunun saf mantığı (Node'da test edilir). Rapor egitim_rapor() satırlarıdır; durum ve gecikme
   veritabanında hesaplanır (egitim_durum_hesapla), burada yalnızca sayılır, süzülür ve metne çevrilir. Puandan otomatik karar çıkmaz. */
import { GROUPS, fmtD } from '../util.js';
import { raporDurumu, kalanGunMetni } from './durum.js';
import { gunFarki } from './atama.js';

// Özet kutuları (brif: tamamlanan, devam eden, geciken, mentor onayı bekleyen). Başlamamış ve sıradaki bölümü hazırlanan kişiler "diger"dir:
// kutularda yoktur ama tabloda ve toplamda vardır.
export const RAPOR_KUTULARI = [
  { anahtar: 'tamamlandi', etiket: 'Tamamlanan' },
  { anahtar: 'devam', etiket: 'Devam eden' },
  { anahtar: 'geciken', etiket: 'Geciken' },
  { anahtar: 'mentor_bekliyor', etiket: 'Mentor onayı bekleyen' },
];

const KUTU = new Set(RAPOR_KUTULARI.map((k) => k.anahtar));
const satirlar = (x) => (Array.isArray(x) ? x.filter((r) => r && typeof r === 'object') : []);
// durum → kutu anahtarı ('diger' dahil)
const kutuAnahtari = (durum) => (KUTU.has(durum) ? durum : 'diger');
const sifir = () => ({ tamamlandi: 0, devam: 0, geciken: 0, mentor_bekliyor: 0, diger: 0, toplam: 0 });
const grupAdi = (g) => GROUPS[g]?.label ?? g ?? '';

export function raporSay(rows) {
  const s = sifir();
  for (const r of satirlar(rows)) { s[kutuAnahtari(r.durum)] += 1; s.toplam += 1; }
  return s;
}

// Pozisyon başına sayılar. Sıra GROUPS'taki sıradır; tanımsız grup sona gider. Satırı olmayan pozisyon listelenmez.
export function pozisyonSatirlari(rows) {
  const harita = new Map();
  for (const r of satirlar(rows)) {
    const g = typeof r.grup === 'string' ? r.grup : '';
    if (!harita.has(g)) harita.set(g, { grup: g, ad: grupAdi(g), ...sifir() });
    const p = harita.get(g);
    p[kutuAnahtari(r.durum)] += 1;
    p.toplam += 1;
  }
  const sira = Object.keys(GROUPS);
  const yer = (g) => { const i = sira.indexOf(g); return i === -1 ? sira.length : i; };
  return [...harita.values()].sort((a, b) => yer(a.grup) - yer(b.grup) || a.grup.localeCompare(b.grup));
}

// Kutuya tıklayınca listeyi süzer; null / undefined hepsini verir; bilinmeyen anahtar boş liste verir.
export function raporSuz(rows, anahtar) {
  const l = satirlar(rows);
  if (anahtar === null || anahtar === undefined) return l;
  return l.filter((r) => kutuAnahtari(r.durum) === anahtar);
}

// egitim_rapor satırı → ekranda gösterilecek metinler. bugun: Nicosia saatiyle bugünün ISO tarihi.
// Hedef yalnızca devam eden ve geciken bölümde gösterilir (testi geçen için anlamsızdır). Mentoru olmayan satır uyarı taşır.
export function raporSatiri(x, bugun) {
  const o = x && typeof x === 'object' ? x : {};
  const durum = raporDurumu(o.durum);
  const bolum = o.bolum && typeof o.bolum === 'object' ? o.bolum : null;
  const hedefli = (durum.anahtar === 'devam' || durum.anahtar === 'geciken') && typeof o.due_on === 'string' && o.due_on !== '';
  const puan = Number.isFinite(o.puan) ? o.puan : null;
  const mentor = !o.mentor_yok && o.mentor_ad ? `Mentor: ${o.mentor_ad}${o.yedek_ad ? ` · Yedek: ${o.yedek_ad}` : ''}` : '';
  return {
    id: o.assignment_id ?? '',
    kisiId: o.profile_id ?? '',
    ad: o.ad ?? '',
    grupAdi: grupAdi(o.grup),
    programAdi: o.program || (o.grup ? `${grupAdi(o.grup)} programı` : ''),
    durum,
    bolumMetni: bolum && bolum.baslik ? `${bolum.baslik}${Number.isInteger(bolum.sira) && Number.isInteger(bolum.toplam) ? ` · ${bolum.sira} / ${bolum.toplam}` : ''}` : '',
    hedefMetni: hedefli ? `Hedef: ${fmtD(o.due_on)} · ${kalanGunMetni(gunFarki(bugun, o.due_on) ?? 0, durum.anahtar === 'geciken')}` : '',
    puanMetni: puan === null ? '' : `${durum.anahtar === 'mentor_bekliyor' || durum.anahtar === 'tamamlandi' ? 'Test puanı' : 'Son test puanı'}: ${puan}`,
    mentorMetni: mentor,
    uyari: o.mentor_yok ? 'Mentor ve yedek mentor yok; onayı yalnızca Yönetici ve Manager verir.' : '',
  };
}

// Menü rozetinin ekran okuyucu metni; sayı yoksa veya sıfırsa rozet gösterilmez ('' döner)
export function rozetEtiketi(sayi) {
  return Number.isInteger(sayi) && sayi > 0 ? `${sayi} eğitim işlemi sizi bekliyor` : '';
}
