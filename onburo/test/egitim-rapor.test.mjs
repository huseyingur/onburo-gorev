// Çalıştırma: cd onburo && node --test test/egitim-rapor.test.mjs
// Eğitim 3. aşama: rapor ekranının saf mantığı (lib/egitim/rapor.js) ve rapor durum etiketleri (lib/egitim/durum.js).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { RAPOR_DURUMU, raporDurumu } from '../lib/egitim/durum.js';
import { RAPOR_KUTULARI, raporSay, pozisyonSatirlari, raporSuz, raporSatiri, rozetEtiketi } from '../lib/egitim/rapor.js';

const BUGUN = '2026-12-28';
let n = 0;
const satir = (o = {}) => ({
  assignment_id: `a${++n}`, profile_id: `p${n}`, ad: `Kişi ${n}`, grup: 'receptionist', program: 'ÖRNEK Resepsiyonist',
  mentor_ad: 'Mert Mentor', yedek_ad: null, mentor_yok: false, durum: 'devam',
  bolum: { id: `b${n}`, baslik: 'Yangın güvenliği', sira: 2, toplam: 5 }, due_on: '2026-12-31', geciken: false, puan: null, ...o,
});

test('raporDurumu: her rapor durumunun etiketi ve tonu var; bilinmeyen durum "Başlamadı" gibi gösterilir', () => {
  for (const k of ['tamamlandi', 'mentor_bekliyor', 'geciken', 'devam', 'baslamadi', 'hazirlaniyor']) {
    assert.ok(RAPOR_DURUMU[k].etiket, k);
    assert.equal(raporDurumu(k).anahtar, k);
  }
  assert.equal(raporDurumu('geciken').ton, 'is-late');
  assert.equal(raporDurumu('tamamlandi').ton, 'is-ok');
  assert.equal(raporDurumu('mentor_bekliyor').etiket, 'Mentor onayı bekleniyor');
  assert.equal(raporDurumu('???').anahtar, 'baslamadi');
  assert.equal(raporDurumu(undefined).anahtar, 'baslamadi');
});

test('RAPOR_KUTULARI: brifteki dört durum, bu sırayla', () => {
  assert.deepEqual(RAPOR_KUTULARI.map((k) => k.anahtar), ['tamamlandi', 'devam', 'geciken', 'mentor_bekliyor']);
  assert.deepEqual(RAPOR_KUTULARI.map((k) => k.etiket), ['Tamamlanan', 'Devam eden', 'Geciken', 'Mentor onayı bekleyen']);
});

test('raporSay: durumları sayar; başlamamış ve hazırlanan "diger"e girer; toplam tüm satırlardır', () => {
  const s = raporSay([satir({ durum: 'tamamlandi' }), satir({ durum: 'devam' }), satir({ durum: 'devam' }), satir({ durum: 'geciken', geciken: true }),
    satir({ durum: 'mentor_bekliyor' }), satir({ durum: 'baslamadi' }), satir({ durum: 'hazirlaniyor' })]);
  assert.deepEqual(s, { tamamlandi: 1, devam: 2, geciken: 1, mentor_bekliyor: 1, diger: 2, toplam: 7 });
});

test('raporSay: boş, null ve bozuk girdi sıfır döner', () => {
  const sifir = { tamamlandi: 0, devam: 0, geciken: 0, mentor_bekliyor: 0, diger: 0, toplam: 0 };
  assert.deepEqual(raporSay([]), sifir);
  assert.deepEqual(raporSay(null), sifir);
  assert.deepEqual(raporSay([null, undefined, 5]), sifir);
});

test('pozisyonSatirlari: pozisyon başına sayılar; sıra uygulamadaki grup sırasıyla; boş pozisyon yok', () => {
  const p = pozisyonSatirlari([
    satir({ grup: 'bellboy', durum: 'devam' }), satir({ grup: 'receptionist', durum: 'geciken' }), satir({ grup: 'receptionist', durum: 'mentor_bekliyor' }),
    satir({ grup: 'supervisor', durum: 'tamamlandi' }), satir({ grup: 'receptionist', durum: 'baslamadi' }),
  ]);
  assert.deepEqual(p.map((x) => x.grup), ['supervisor', 'receptionist', 'bellboy']);
  assert.equal(p[1].ad, 'Resepsiyonist');
  assert.deepEqual({ ...p[1] }, { grup: 'receptionist', ad: 'Resepsiyonist', tamamlandi: 0, devam: 0, geciken: 1, mentor_bekliyor: 1, diger: 1, toplam: 3 });
  assert.equal(p[0].tamamlandi, 1);
});

test('pozisyonSatirlari: bilinmeyen grup sona, adı boş olmadan eklenir', () => {
  const p = pozisyonSatirlari([satir({ grup: 'yeni_grup' }), satir({ grup: 'supervisor' })]);
  assert.deepEqual(p.map((x) => x.grup), ['supervisor', 'yeni_grup']);
  assert.equal(p[1].ad, 'yeni_grup');
});

test('raporSuz: kutu anahtarına göre süzer; null hepsini verir; diger başlamamış ve hazırlananları verir', () => {
  const l = [satir({ durum: 'devam' }), satir({ durum: 'geciken' }), satir({ durum: 'baslamadi' }), satir({ durum: 'hazirlaniyor' }), satir({ durum: 'tamamlandi' })];
  assert.equal(raporSuz(l, null).length, 5);
  assert.equal(raporSuz(l, undefined).length, 5);
  assert.deepEqual(raporSuz(l, 'geciken').map((x) => x.durum), ['geciken']);
  assert.deepEqual(raporSuz(l, 'diger').map((x) => x.durum), ['baslamadi', 'hazirlaniyor']);
  assert.equal(raporSuz(l, 'yok-boyle-bir-durum').length, 0);
  assert.equal(raporSuz('bozuk', 'devam').length, 0);
});

test('raporSatiri: devam eden satırda bölüm, sıra, hedef ve kalan gün', () => {
  const r = raporSatiri(satir({ ad: 'Ayşe Yılmaz' }), BUGUN);
  assert.equal(r.ad, 'Ayşe Yılmaz');
  assert.equal(r.grupAdi, 'Resepsiyonist');
  assert.equal(r.bolumMetni, 'Yangın güvenliği · 2 / 5');
  assert.match(r.hedefMetni, /^Hedef: .* · 3 gün kaldı$/);
  assert.equal(r.durum.anahtar, 'devam');
  assert.equal(r.mentorMetni, 'Mentor: Mert Mentor');
  assert.equal(r.uyari, '');
  assert.equal(r.puanMetni, '');
});

test('raporSatiri: geciken satırda gecikme günü; yedek mentor adı gösterilir', () => {
  const r = raporSatiri(satir({ durum: 'geciken', geciken: true, due_on: '2026-12-26', yedek_ad: 'Yasemin Yedek' }), BUGUN);
  assert.match(r.hedefMetni, /^Hedef: .* · 2 gün gecikti$/);
  assert.equal(r.durum.anahtar, 'geciken');
  assert.equal(r.mentorMetni, 'Mentor: Mert Mentor · Yedek: Yasemin Yedek');
});

test('raporSatiri: bugün son gün; onay bekleyen ve tamamlanan satırda hedef gösterilmez, puan gösterilir', () => {
  assert.match(raporSatiri(satir({ due_on: BUGUN }), BUGUN).hedefMetni, /Bugün son gün$/);
  const b = raporSatiri(satir({ durum: 'mentor_bekliyor', due_on: '2026-12-20', puan: 90 }), BUGUN);
  assert.equal(b.hedefMetni, '');
  assert.equal(b.puanMetni, 'Test puanı: 90');
  const d = raporSatiri(satir({ durum: 'devam', puan: 60 }), BUGUN);
  assert.equal(d.puanMetni, 'Son test puanı: 60');
});

test('raporSatiri: tamamlanan ve hazırlanan satırda bölüm yok; metinler boş, çökme yok', () => {
  const t = raporSatiri(satir({ durum: 'tamamlandi', bolum: null, due_on: null }), BUGUN);
  assert.equal(t.bolumMetni, '');
  assert.equal(t.hedefMetni, '');
  assert.equal(t.durum.etiket, 'Tamamlandı');
  const h = raporSatiri(satir({ durum: 'hazirlaniyor', bolum: null, due_on: null }), BUGUN);
  assert.equal(h.durum.anahtar, 'hazirlaniyor');
  assert.equal(h.bolumMetni, '');
});

test('raporSatiri: mentoru olmayan satır uyarı verir ve mentor adı göstermez', () => {
  const r = raporSatiri(satir({ mentor_yok: true, mentor_ad: null, yedek_ad: null }), BUGUN);
  assert.equal(r.mentorMetni, '');
  assert.match(r.uyari, /Mentor ve yedek mentor yok/);
  assert.match(r.uyari, /Yönetici ve Manager/);
});

test('raporSatiri: pasif mentor adı kalsa bile mentor_yok ise ad gösterilmez', () => {
  const r = raporSatiri(satir({ mentor_yok: true, mentor_ad: 'Eski Mentor' }), BUGUN);
  assert.equal(r.mentorMetni, '');
});

test('raporSatiri: program adı boşsa pozisyon adından üretilir; eksik/bozuk satır çökmez', () => {
  assert.equal(raporSatiri(satir({ program: '' }), BUGUN).programAdi, 'Resepsiyonist programı');
  assert.equal(raporSatiri(satir({ program: 'Kendi adı' }), BUGUN).programAdi, 'Kendi adı');
  const bos = raporSatiri(null, BUGUN);
  assert.equal(bos.ad, '');
  assert.equal(bos.durum.anahtar, 'baslamadi');
  assert.equal(raporSatiri({}, BUGUN).bolumMetni, '');
});

test('raporSatiri: kişi bilgisi (id) ve atama kimliği taşınır', () => {
  const x = satir();
  const r = raporSatiri(x, BUGUN);
  assert.equal(r.id, x.assignment_id);
  assert.equal(r.kisiId, x.profile_id);
});

test('rozetEtiketi: sayı yoksa veya sıfırsa boş; sayıda ekran okuyucu metni', () => {
  assert.equal(rozetEtiketi(0), '');
  assert.equal(rozetEtiketi(null), '');
  assert.equal(rozetEtiketi('x'), '');
  assert.equal(rozetEtiketi(-2), '');
  assert.equal(rozetEtiketi(3), '3 eğitim işlemi sizi bekliyor');
});

test('rapor satırı alanları migration_v84.sql çıktısıyla aynı anahtarlardır', () => {
  const sql = readFileSync(new URL('../supabase/migration_v84.sql', import.meta.url), 'utf8');
  for (const k of ['assignment_id', 'profile_id', 'ad', 'grup', 'program', 'mentor_ad', 'yedek_ad', 'mentor_yok', 'durum', 'bolum', 'due_on', 'geciken', 'puan']) {
    assert.match(sql, new RegExp(`'${k}',`), `rapor çıktısında ${k} yok`);
  }
  const r = raporSatiri(satir(), BUGUN);
  assert.ok(r.id && r.kisiId);
});
