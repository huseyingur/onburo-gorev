// Çalıştırma: cd onburo && node --test test/egitim-durum.test.mjs
// Eğitim 2. aşama: bölüm durumu etiketleri, kalan gün metni, sıradaki adım (lib/egitim/durum.js). Saf fonksiyonlar.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { BOLUM_DURUMU, bolumDurumu, kalanGunMetni, siradakiAdim, menuGorunur, GECME_NOTU } from '../lib/egitim/durum.js';

const ID = 'e2000000-0000-4000-8000-000000000011';

test('BOLUM_DURUMU: altı durumun etiketi ve rozet tonu var', () => {
  assert.deepEqual(Object.keys(BOLUM_DURUMU).sort(), ['devam', 'geciken', 'hazirlaniyor', 'kilitli', 'mentor_bekliyor', 'tamamlandi']);
  assert.equal(BOLUM_DURUMU.tamamlandi.etiket, 'Tamamlandı');
  assert.equal(BOLUM_DURUMU.devam.etiket, 'Devam ediyor');
  assert.equal(BOLUM_DURUMU.mentor_bekliyor.etiket, 'Mentor onayı bekleniyor');
  assert.equal(BOLUM_DURUMU.kilitli.etiket, 'Kilitli');
  assert.equal(BOLUM_DURUMU.hazirlaniyor.etiket, 'Sonraki bölüm hazırlanıyor');
  assert.equal(BOLUM_DURUMU.geciken.etiket, 'Geciken');
  for (const d of Object.values(BOLUM_DURUMU)) assert.equal(typeof d.ton, 'string');
});

test('bolumDurumu: yalnızca devam eden ve geciken bölüm "geciken" olur', () => {
  assert.equal(bolumDurumu({ durum: 'devam', geciken: true }).anahtar, 'geciken');
  assert.equal(bolumDurumu({ durum: 'devam', geciken: false }).anahtar, 'devam');
  // Testi geçmiş, mentor onayı bekleyen bölüm süresi geçse de geciken sayılmaz
  assert.equal(bolumDurumu({ durum: 'mentor_bekliyor', geciken: true }).anahtar, 'mentor_bekliyor');
  assert.equal(bolumDurumu({ durum: 'tamamlandi' }).anahtar, 'tamamlandi');
  assert.equal(bolumDurumu({ durum: 'kilitli' }).etiket, 'Kilitli');
  assert.equal(bolumDurumu({ durum: 'hazirlaniyor' }).etiket, 'Sonraki bölüm hazırlanıyor');
});

test('bolumDurumu: bilinmeyen veya eksik durum kilitli gibi gösterilir (çökmez)', () => {
  for (const b of [{ durum: 'x' }, {}, null, undefined, { durum: 'toString' }]) assert.equal(bolumDurumu(b).anahtar, 'kilitli', String(b && b.durum));
});

test('kalanGunMetni: kaldı, bugün son gün, gecikti', () => {
  assert.equal(kalanGunMetni(3, false), '3 gün kaldı');
  assert.equal(kalanGunMetni(1, false), '1 gün kaldı');
  assert.equal(kalanGunMetni(0, false), 'Bugün son gün');
  assert.equal(kalanGunMetni(-1, true), '1 gün gecikti');
  assert.equal(kalanGunMetni(-12, true), '12 gün gecikti');
});

test('kalanGunMetni: süre yoksa boş, geciken ama sayı tutarsızsa en az 1 gün gecikti', () => {
  assert.equal(kalanGunMetni(null, false), '');
  assert.equal(kalanGunMetni(undefined, false), '');
  assert.equal(kalanGunMetni('x', false), '');
  assert.equal(kalanGunMetni(0, true), '1 gün gecikti');
  assert.equal(kalanGunMetni(2, true), '1 gün gecikti');
});

test('siradakiAdim: devam eden bölümde dersler bitmediyse derse devam', () => {
  assert.deepEqual(siradakiAdim({ id: ID, durum: 'devam', alt_bolum_sayisi: 3, tamamlanan: 1 }), { metin: 'Derse devam et', href: `#egitim/bolum/${ID}` });
  assert.deepEqual(siradakiAdim({ id: ID, durum: 'devam', alt_bolum_sayisi: 3, tamamlanan: 0 }), { metin: 'Derse başla', href: `#egitim/bolum/${ID}` });
});

test('siradakiAdim: tüm alt bölümler bittiyse bölüm testi', () => {
  assert.deepEqual(siradakiAdim({ id: ID, durum: 'devam', alt_bolum_sayisi: 3, tamamlanan: 3 }), { metin: 'Bölüm testine başla', href: `#egitim/test/${ID}` });
});

test('siradakiAdim: mentor onayı bekleyen ve tamamlanan bölüm sayfasına gider', () => {
  assert.deepEqual(siradakiAdim({ id: ID, durum: 'mentor_bekliyor' }), { metin: 'Mentor onayı bekleniyor', href: `#egitim/bolum/${ID}` });
  assert.deepEqual(siradakiAdim({ id: ID, durum: 'tamamlandi' }), { metin: 'Gözden geçir', href: `#egitim/bolum/${ID}` });
});

test('siradakiAdim: kilitli ve hazırlanan bölümde bağlantı yoktur', () => {
  assert.deepEqual(siradakiAdim({ id: ID, durum: 'kilitli' }), { metin: 'Henüz açılmadı', href: null });
  assert.deepEqual(siradakiAdim({ id: null, durum: 'hazirlaniyor' }), { metin: 'Sonraki bölüm hazırlanıyor', href: null });
});

test('siradakiAdim: alt bölüm sayısı bilinmiyorsa bölüm sayfasına gider; bozuk girdi çökmez', () => {
  assert.equal(siradakiAdim({ id: ID, durum: 'devam' }).href, `#egitim/bolum/${ID}`);
  for (const b of [null, undefined, {}, { durum: 'x' }]) assert.equal(siradakiAdim(b).href, null);
});

// ===== Menü görünürlüğü: ataması olan, mentor olan veya Yönetici / Manager =====
test('menuGorunur: Yönetici ve Manager her zaman görür', () => {
  assert.equal(menuGorunur({ isAdmin: true, benim: null, mentorListesi: [] }), true);
});

test('menuGorunur: açık veya tamamlanmış ataması olan personel görür', () => {
  assert.equal(menuGorunur({ benim: { assignment_id: 'a', durum: 'devam' } }), true);
  assert.equal(menuGorunur({ benim: { assignment_id: 'a', durum: 'tamamlandi' } }), true);
});

test('menuGorunur: yalnızca iptal edilmiş ataması olan görmez', () => {
  assert.equal(menuGorunur({ benim: { assignment_id: 'a', durum: 'iptal' } }), false);
});

test('menuGorunur: mentorluk yaptığı personeli olan görür; boş liste görmez', () => {
  assert.equal(menuGorunur({ benim: null, mentorListesi: [{ assignment_id: 'a' }] }), true);
  assert.equal(menuGorunur({ benim: null, mentorListesi: [] }), false);
});

test('menuGorunur: hiçbir şey yoksa, bozuk veya eksik veri varsa görünmez (çökmez)', () => {
  for (const g of [{}, { benim: null }, { benim: undefined, mentorListesi: null }, { benim: 'x', mentorListesi: 'y' }, undefined]) assert.equal(menuGorunur(g), false, JSON.stringify(g));
});

test('menuGorunur: tekrar eğitimi olan personel görür (yaklaşan, dolan, okunmalı ya da başlamış)', () => {
  assert.equal(menuGorunur({ benim: null, mentorListesi: [], tekrarlar: [{ section_id: 'b', durum: 'doldu' }] }), true);
  assert.equal(menuGorunur({ tekrarlar: [{}] }), true);
  assert.equal(menuGorunur({ benim: { assignment_id: 'a', durum: 'iptal' }, tekrarlar: [{ durum: 'yaklasiyor' }] }), true);
});

test('menuGorunur: boş, null ve bozuk tekrar listesi menüyü açmaz; diğer kurallar değişmez', () => {
  for (const t of [[], null, undefined, 'x', 5, {}]) assert.equal(menuGorunur({ tekrarlar: t }), false, String(t));
  assert.equal(menuGorunur({ isAdmin: true, tekrarlar: [] }), true);
  assert.equal(menuGorunur({ benim: { assignment_id: 'a', durum: 'devam' }, tekrarlar: null }), true);
  assert.equal(menuGorunur({ mentorListesi: [{ assignment_id: 'a' }], tekrarlar: [] }), true);
});

test('GECME_NOTU: veritabanındaki geçme notuyla aynı (80)', () => {
  assert.equal(GECME_NOTU, 80);
  const sql = readFileSync(new URL('../supabase/migration_v77.sql', import.meta.url), 'utf8');
  assert.match(sql, /gecti := puan >= 80;/);
});
