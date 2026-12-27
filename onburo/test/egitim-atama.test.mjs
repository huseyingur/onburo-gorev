// Çalıştırma: cd onburo && node --test test/egitim-atama.test.mjs
// Eğitim 2. aşama: mentor ve atama ekranlarının saf mantığı (lib/egitim/atama.js).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import {
  MENTOR_GRUPLARI, mentorAdaylari, atanabilirKisiler, programDurumu, mentorSonucMetni, topluSonuc, topluOnizleme, gunFarki, mentorSatiri, atamaSatiri,
} from '../lib/egitim/atama.js';
import { fmtD } from '../lib/util.js';

const kisi = (id, ad, grup, aktif = true) => ({ id, full_name: ad, user_group: grup, active: aktif });
const ORNEK = [
  kisi('p1', 'Zeynep Resepsiyon', 'receptionist'),
  kisi('p2', 'Ali Resepsiyon', 'receptionist'),
  kisi('p3', 'Pasif Kişi', 'receptionist', false),
  kisi('p4', 'Bora Bellboy', 'bellboy'),
  kisi('p5', 'Süpervizör Selin', 'supervisor'),
  kisi('p6', 'Shift Şule', 'shift_leader'),
  kisi('p7', 'Yönetici Yasin', 'admin'),
  kisi('p8', 'Manager Mert', 'manager'),
  kisi('p9', 'Trainee Tolga', 'trainee'),
  kisi('p10', 'Kort Kaan', 'kort'),
  kisi('p11', 'Pasif Süpervizör', 'supervisor', false),
];

test('MENTOR_GRUPLARI veritabanındaki egitim_mentor_olabilir ile aynı gruplardır', () => {
  const sql = readFileSync(new URL('../supabase/migration_v76.sql', import.meta.url), 'utf8');
  const m = sql.match(/p\.user_group in \(([^)]*)\)\s*\n\s*from profiles p where p\.id = p_profile/);
  assert.ok(m, 'egitim_mentor_olabilir bulunamadı');
  const db = m[1].split(',').map((x) => x.trim().replace(/'/g, '')).sort();
  assert.deepEqual([...MENTOR_GRUPLARI].sort(), db);
});

test('mentorAdaylari: yalnızca aktif Süpervizör, Shift Leader, Yönetici, Manager; ada göre; belirtilenler hariç', () => {
  const l = mentorAdaylari(ORNEK);
  assert.deepEqual(l.map((x) => x.id), ['p8', 'p6', 'p5', 'p7']); // Manager Mert, Shift Şule, Süpervizör Selin, Yönetici Yasin (tr sıralaması)
  assert.deepEqual(mentorAdaylari(ORNEK, { haric: ['p5', null, undefined] }).map((x) => x.id), ['p8', 'p6', 'p7']);
  assert.ok(l.every((x) => typeof x.ad === 'string' && typeof x.grupAdi === 'string'));
  assert.equal(l.find((x) => x.id === 'p5').grupAdi, 'Süpervizör');
  assert.deepEqual(mentorAdaylari(null), []);
});

test('atanabilirKisiler: programı olabilen pozisyonlardan, aktif ve açık ataması olmayanlar', () => {
  const acik = [{ profile_id: 'p2', closed_at: null }, { profile_id: 'p1', closed_at: '2026-12-01T00:00:00Z' }];
  const l = atanabilirKisiler(ORNEK, acik);
  // p1: kapalı ataması var ama açığı yok → atanabilir; p2: açık atama var → yok; p3 pasif; p9 trainee ve p10 kort programsız; Yönetici ve Manager programsız
  assert.deepEqual(l.map((x) => x.id).sort(), ['p1', 'p4', 'p5', 'p6']);
  assert.equal(l.find((x) => x.id === 'p4').grupAdi, 'Bellboy');
  assert.deepEqual(atanabilirKisiler(undefined, undefined), []);
});

test('programDurumu: program yok / ilk bölüm yok / yayınlanmamış / hazır; arşivli ve sıra dikkate alınır', () => {
  const programs = [{ id: 'g1', user_group: 'receptionist', name: '', archived_at: null }, { id: 'g2', user_group: 'bellboy', name: 'Bellboy özel', archived_at: null }, { id: 'g3', user_group: 'buggy', name: '', archived_at: null }];
  const sections = [
    { id: 's1', program_id: 'g1', sort_order: 2, published_at: null, archived_at: null },
    { id: 's2', program_id: 'g1', sort_order: 1, published_at: '2026-12-05T08:00:00Z', archived_at: null },
    { id: 's3', program_id: 'g2', sort_order: 1, published_at: null, archived_at: null },
  ];
  assert.deepEqual(programDurumu('receptionist', programs, sections), { hazir: true, neden: '', ad: 'Resepsiyonist programı' });
  assert.equal(programDurumu('bellboy', programs, sections).hazir, false);
  assert.equal(programDurumu('bellboy', programs, sections).neden, 'Programın ilk bölümü yayınlanmadan atama yapılamaz.');
  assert.equal(programDurumu('bellboy', programs, sections).ad, 'Bellboy özel');
  assert.equal(programDurumu('buggy', programs, sections).neden, 'Programın ilk bölümü yayınlanmadan atama yapılamaz.');
  assert.equal(programDurumu('rezidans', programs, sections).neden, 'Bu pozisyon için program yok.');
  assert.equal(programDurumu('rezidans', programs, sections).hazir, false);
  // arşivli ilk bölüm sayılmaz: sıradaki yayınlanmış değilse hazır değil
  const arsivli = sections.map((s) => (s.id === 's2' ? { ...s, archived_at: '2026-12-06T00:00:00Z' } : s));
  assert.equal(programDurumu('receptionist', programs, arsivli).hazir, false);
  // sıra eşitse kimliğe göre (veritabanı: sort_order, id)
  const esit = [{ id: 'b', program_id: 'g1', sort_order: 1, published_at: '2026-12-05T08:00:00Z', archived_at: null }, { id: 'a', program_id: 'g1', sort_order: 1, published_at: null, archived_at: null }];
  assert.equal(programDurumu('receptionist', programs, esit).hazir, false);
  assert.equal(programDurumu(null, null, null).hazir, false);
});

test('mentorSonucMetni: üç sonuç ve bilinmeyen için genel ileti', () => {
  assert.equal(mentorSonucMetni('acildi'), 'Sonraki bölüm açıldı');
  assert.equal(mentorSonucMetni('hazirlaniyor'), 'Sonraki bölüm hazırlanıyor');
  assert.equal(mentorSonucMetni('tamamlandi'), 'Program tamamlandı');
  assert.equal(mentorSonucMetni('x'), 'Onaylandı');
  assert.equal(mentorSonucMetni(null), 'Onaylandı');
});

test('topluSonuc: atanan sayısı ve atlananlar nedenleriyle; bozuk veri çökertmez', () => {
  const r = topluSonuc({ atanan: 3, atlanan: [{ id: 'a', ad: 'Ali', neden: 'Pasif kişi' }, { id: 'b', ad: 'Bora', neden: 'Açık ataması var' }] });
  assert.equal(r.ozet, '3 kişiye atandı, 2 kişi atlandı.');
  assert.deepEqual(r.atlanan, [{ id: 'a', ad: 'Ali', neden: 'Pasif kişi' }, { id: 'b', ad: 'Bora', neden: 'Açık ataması var' }]);
  assert.equal(topluSonuc({ atanan: 1, atlanan: [] }).ozet, '1 kişiye atandı.');
  assert.equal(topluSonuc({ atanan: 0, atlanan: [] }).ozet, 'Atanacak kişi bulunamadı.');
  assert.equal(topluSonuc({ atanan: 0, atlanan: [{ id: 'a', ad: 'Ali', neden: 'Pasif kişi' }] }).ozet, 'Kimse atanmadı, 1 kişi atlandı.');
  assert.deepEqual(topluSonuc(null), { ozet: 'Atanacak kişi bulunamadı.', atlanan: [] });
  assert.deepEqual(topluSonuc({ atanan: 'x', atlanan: 'y' }).atlanan, []);
  assert.deepEqual(topluSonuc({ atanan: 0, atlanan: [{ id: 'a' }] }).atlanan, [{ id: 'a', ad: '', neden: '' }]);
});

test('gunFarki: tarihler arası gün (ay ve yıl sınırı dahil), geçersizde null', () => {
  assert.equal(gunFarki('2026-12-27', '2026-12-30'), 3);
  assert.equal(gunFarki('2026-12-30', '2026-12-27'), -3);
  assert.equal(gunFarki('2026-12-30', '2026-12-30'), 0);
  assert.equal(gunFarki('2026-12-30', '2027-01-02'), 3);
  assert.equal(gunFarki('2026-02-27', '2026-03-01'), 2);
  assert.equal(gunFarki(null, '2026-12-30'), null);
  assert.equal(gunFarki('2026-12-30', 'x'), null);
});

const SATIR = {
  assignment_id: 'a1', kisi: { id: 'p1', ad: 'Zeynep Resepsiyon', grup: 'receptionist' }, bolum: { id: 's1', baslik: 'ÖRNEK: Karşılama' },
  durum: 'mentor_bekliyor', puan: 90, due_on: '2026-12-30', geciken: false, mentor_yok: false,
};

test('mentorSatiri: onay bekleyende "Tamam" vardır, başka durumda yoktur', () => {
  const s = mentorSatiri(SATIR, '2026-12-27');
  assert.equal(s.tamamVar, true);
  assert.equal(s.ad, 'Zeynep Resepsiyon');
  assert.equal(s.grupAdi, 'Resepsiyonist');
  assert.equal(s.bolumBaslik, 'ÖRNEK: Karşılama');
  assert.equal(s.durum.etiket, 'Mentor onayı bekleniyor');
  assert.equal(s.puanMetni, 'Test puanı: 90');
  assert.equal(s.hedefMetni, ''); // test geçilmiş; hedef süre artık sormaz
  for (const d of ['devam', 'kilitli', 'hazirlaniyor', 'tamamlandi']) assert.equal(mentorSatiri({ ...SATIR, durum: d }, '2026-12-27').tamamVar, false, d);
});

test('mentorSatiri: devam eden bölümde hedef tarih ve kalan gün; gecikmede gecikme metni', () => {
  const kalan = mentorSatiri({ ...SATIR, durum: 'devam', puan: null }, '2026-12-27');
  assert.equal(kalan.hedefMetni, `Hedef: ${fmtD('2026-12-30')} · 3 gün kaldı`);
  assert.equal(kalan.puanMetni, '');
  assert.equal(kalan.durum.etiket, 'Devam ediyor');
  const gec = mentorSatiri({ ...SATIR, durum: 'devam', puan: 60, geciken: true }, '2026-12-31');
  assert.equal(gec.hedefMetni, `Hedef: ${fmtD('2026-12-30')} · 1 gün gecikti`);
  assert.equal(gec.durum.etiket, 'Geciken');
  assert.equal(gec.puanMetni, 'Son test puanı: 60'); // geçilmemiş test: son deneme
});

test('mentorSatiri: sıradaki bölüm hazırlanırken bölüm adı yoktur; mentor yoksa uyarı; eksik veri çökertmez', () => {
  const h = mentorSatiri({ ...SATIR, bolum: null, durum: 'hazirlaniyor', puan: null, due_on: null }, '2026-12-27');
  assert.equal(h.bolumBaslik, '');
  assert.equal(h.durum.etiket, 'Sonraki bölüm hazırlanıyor');
  assert.equal(h.hedefMetni, '');
  assert.equal(mentorSatiri({ ...SATIR, mentor_yok: true }, '2026-12-27').uyari, 'Mentor ve yedek mentor yok; onayı yalnızca Yönetici ve Manager verir.');
  assert.equal(mentorSatiri(SATIR, '2026-12-27').uyari, '');
  const bos = mentorSatiri({}, '2026-12-27');
  assert.equal(bos.ad, '');
  assert.equal(bos.tamamVar, false);
  assert.equal(mentorSatiri(null, '2026-12-27').tamamVar, false);
});

test('atamaSatiri: kişi, pozisyon, program, mentor adları; durum ve işlem yetkisi', () => {
  const programs = [{ id: 'g1', user_group: 'receptionist', name: '', archived_at: null }];
  const a = { id: 'a1', profile_id: 'p1', program_id: 'g1', mentor_id: 'p5', backup_mentor_id: 'p6', start_date: '2026-12-30', closed_at: null, closed_reason: null };
  const s = atamaSatiri(a, ORNEK, programs);
  assert.equal(s.ad, 'Zeynep Resepsiyon');
  assert.equal(s.grupAdi, 'Resepsiyonist');
  assert.equal(s.programAdi, 'Resepsiyonist programı');
  assert.equal(s.mentorAd, 'Süpervizör Selin');
  assert.equal(s.yedekAd, 'Shift Şule');
  assert.equal(s.durum.anahtar, 'acik');
  assert.equal(s.islemVar, true);
  const kapali = atamaSatiri({ ...a, closed_at: '2026-12-31T00:00:00Z', closed_reason: 'iptal' }, ORNEK, programs);
  assert.equal(kapali.durum.anahtar, 'iptal');
  assert.equal(kapali.durum.etiket, 'Kapatıldı');
  assert.equal(kapali.islemVar, false);
  assert.equal(atamaSatiri({ ...a, closed_at: 'x', closed_reason: 'tamamlandi' }, ORNEK, programs).durum.etiket, 'Tamamlandı');
  const eksik = atamaSatiri({ ...a, profile_id: 'yok', mentor_id: null, backup_mentor_id: null, program_id: 'yok' }, ORNEK, programs);
  assert.equal(eksik.ad, 'Bilinmeyen kişi');
  assert.equal(eksik.mentorAd, '');
  assert.equal(eksik.programAdi, '');
});

test('topluOnizleme: pozisyondaki aktif ve açık ataması olmayanlar atanacak, ötekiler atlanacak', () => {
  const acik = [{ profile_id: 'p2', closed_at: null }, { profile_id: 'p1', closed_at: '2026-12-01T00:00:00Z' }];
  // Resepsiyonist: p1 (kapalı atama → atanır), p2 (açık atama → atlanır), p3 (pasif → atlanır)
  assert.deepEqual(topluOnizleme(ORNEK, acik, 'receptionist'), { atanacak: 1, atlanacak: 2 });
  assert.deepEqual(topluOnizleme(ORNEK, acik, 'bellboy'), { atanacak: 1, atlanacak: 0 });
  assert.deepEqual(topluOnizleme(ORNEK, acik, 'buggy'), { atanacak: 0, atlanacak: 0 });
  assert.deepEqual(topluOnizleme(null, null, 'bellboy'), { atanacak: 0, atlanacak: 0 });
});
