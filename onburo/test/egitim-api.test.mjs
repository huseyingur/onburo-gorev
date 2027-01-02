// Çalıştırma: cd onburo && node --test test/egitim-api.test.mjs
// Eğitim RPC sarmalayıcıları (lib/egitim/api.js): doğru işlev adı ve parametre adlarıyla çağrılır, hata fırlatılır,
// ve sarmalayıcıların imzaları supabase/migration_v77.sql, migration_v84.sql ve migration_v88.sql ile birebir uyumludur.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { fakeDb } from './helpers/fake-db.mjs';
import * as api from '../lib/egitim/api.js';

const A = 'e7000000-0000-4000-8000-000000000001';
const S = 'e2000000-0000-4000-8000-000000000011';
const SS = 'e2000000-0000-4000-8000-000000000021';
const Q = 'e2000000-0000-4000-8000-000000000031';
const T = 'e4000000-0000-4000-8000-000000000001';
const P = 'aaaaaaaa-0000-0000-0000-000000000004';

async function cagri(fn, args, veri = { ok: 1 }) {
  const db = fakeDb([{ data: veri, error: null }]);
  const sonuc = await fn({ db, ...args });
  assert.equal(db.calls.length, 1);
  return { sonuc, call: db.calls[0] };
}

test('benim: egitim_benim, parametresiz; sonucu olduğu gibi döner', async () => {
  const { sonuc, call } = await cagri(api.benim, {}, { assignment_id: A });
  assert.equal(call.kind, 'rpc');
  assert.equal(call.name, 'egitim_benim');
  assert.deepEqual(call.args, {});
  assert.deepEqual(sonuc, { assignment_id: A });
});

test('benim: atama yoksa null döner', async () => {
  const { sonuc } = await cagri(api.benim, {}, null);
  assert.equal(sonuc, null);
});

test('öğrenme çağrıları doğru işlev ve parametre adlarıyla gider', async () => {
  const durumlar = [
    [api.altBolumler, { assignmentId: A, sectionId: S }, 'egitim_alt_bolumler', { p_assignment: A, p_section: S }],
    [api.ders, { assignmentId: A, subsectionId: SS }, 'egitim_ders', { p_assignment: A, p_subsection: SS }],
    [api.soruSonraki, { assignmentId: A, subsectionId: SS }, 'egitim_soru_sonraki', { p_assignment: A, p_subsection: SS }],
    [api.soruCevapla, { assignmentId: A, questionId: Q, optionId: 'b' }, 'egitim_soru_cevapla', { p_assignment: A, p_question: Q, p_option: 'b' }],
    [api.testBaslat, { assignmentId: A, sectionId: S }, 'egitim_test_baslat', { p_assignment: A, p_section: S }],
    [api.testGonder, { testId: T, cevaplar: [{ soru_id: Q, secenek_id: 'a' }] }, 'egitim_test_gonder', { p_test: T, p_cevaplar: [{ soru_id: Q, secenek_id: 'a' }] }],
  ];
  for (const [fn, girdi, ad, args] of durumlar) {
    const { call } = await cagri(fn, girdi);
    assert.equal(call.name, ad);
    assert.deepEqual(call.args, args, ad);
  }
});

test('mentor ve atama çağrıları doğru işlev ve parametre adlarıyla gider', async () => {
  const durumlar = [
    [api.mentorListesi, {}, 'egitim_mentor_listesi', {}],
    [api.mentorTamam, { assignmentId: A, sectionId: S }, 'egitim_mentor_tamam', { p_assignment: A, p_section: S }],
    [api.ata, { profileId: P, start: '2026-12-28', mentorId: A, backupId: null }, 'egitim_ata', { p_profile: P, p_start: '2026-12-28', p_mentor: A, p_backup: null }],
    [api.topluAta, { group: 'receptionist', start: '2026-12-28' }, 'egitim_toplu_ata', { p_group: 'receptionist', p_start: '2026-12-28' }],
    [api.atamaDegistir, { assignmentId: A, mentorId: null, backupId: null }, 'egitim_atama_degistir', { p_assignment: A, p_mentor: null, p_backup: null }],
    [api.atamaKapat, { assignmentId: A }, 'egitim_atama_kapat', { p_assignment: A }],
  ];
  for (const [fn, girdi, ad, args] of durumlar) {
    const { call } = await cagri(fn, girdi);
    assert.equal(call.name, ad);
    assert.deepEqual(call.args, args, ad);
  }
});

test('rapor ve rozet: parametresiz çağrılır; sonuç olduğu gibi döner', async () => {
  const satirlar = [{ assignment_id: A, durum: 'geciken' }];
  const r = await cagri(api.rapor, {}, satirlar);
  assert.equal(r.call.name, 'egitim_rapor');
  assert.deepEqual(r.call.args, {});
  assert.deepEqual(r.sonuc, satirlar);
  const z = await cagri(api.rozet, {}, 3);
  assert.equal(z.call.name, 'egitim_rozet');
  assert.deepEqual(z.call.args, {});
  assert.equal(z.sonuc, 3);
});

test('tekrar çağrıları doğru işlev ve parametre adlarıyla gider', async () => {
  const durumlar = [
    [api.tekrarlarim, {}, 'egitim_tekrarlarim', {}],
    [api.tekrarBasla, { sectionId: S }, 'egitim_tekrar_basla', { p_section: S }],
    [api.tekrarAyarla, { sectionId: S, ay: 12 }, 'egitim_tekrar_ayarla', { p_section: S, p_ay: 12 }],
    [api.tekrarAyarla, { sectionId: S, ay: null }, 'egitim_tekrar_ayarla', { p_section: S, p_ay: null }],
    [api.tekrarOnizle, { sectionId: S, ay: 6 }, 'egitim_tekrar_onizle', { p_section: S, p_ay: 6 }],
    [api.tekrarIsaretle, { sectionId: S, not: 'Check-in adımı değişti' }, 'egitim_tekrar_isaretle', { p_section: S, p_not: 'Check-in adımı değişti' }],
    [api.tekrarIsaretiIptal, { markId: A }, 'egitim_tekrar_isareti_iptal', { p_mark: A }],
    [api.tekrarRaporu, {}, 'egitim_tekrar_raporu', {}],
  ];
  for (const [fn, girdi, ad, args] of durumlar) {
    const { call } = await cagri(fn, girdi);
    assert.equal(call.kind, 'rpc');
    assert.equal(call.name, ad);
    assert.deepEqual(call.args, args, ad);
  }
});

test('tekrar çağrıları: sonuç olduğu gibi döner; verilmeyen ay null gider (undefined değil)', async () => {
  const liste = [{ section_id: S, durum: 'doldu' }];
  assert.deepEqual((await cagri(api.tekrarlarim, {}, liste)).sonuc, liste);
  assert.equal((await cagri(api.tekrarBasla, { sectionId: S }, A)).sonuc, A);
  assert.equal((await cagri(api.tekrarIsaretle, { sectionId: S, not: 'x' }, 14)).sonuc, 14);
  const { call } = await cagri(api.tekrarAyarla, { sectionId: S });
  assert.deepEqual(call.args, { p_section: S, p_ay: null });
});

test('tekrar çağrıları: sunucu hatası olduğu gibi fırlatılır', async () => {
  const hata = { code: 'P0001', message: 'Bu bölümün tekrarı şu an başlatılamaz.' };
  const db = fakeDb([{ data: null, error: hata }]);
  await assert.rejects(() => api.tekrarBasla({ db, sectionId: S }), (e) => e === hata);
});

test('ata: verilmeyen mentor ve yedek null olarak gider (undefined değil)', async () => {
  const { call } = await cagri(api.ata, { profileId: P, start: '2026-12-28' });
  assert.deepEqual(call.args, { p_profile: P, p_start: '2026-12-28', p_mentor: null, p_backup: null });
});

test('hata dönerse sarmalayıcı onu olduğu gibi fırlatır', async () => {
  const hata = { code: 'P0001', message: 'Bu bölüm henüz açılmadı.' };
  const db = fakeDb([{ data: null, error: hata }]);
  await assert.rejects(() => api.altBolumler({ db, assignmentId: A, sectionId: S }), (e) => e === hata);
});

test('rpcHata: sunucunun Türkçe iletisini aynen verir', () => {
  assert.equal(api.rpcHata({ code: 'P0001', message: 'Önce önceki alt bölümü tamamlayın.' }), 'Önce önceki alt bölümü tamamlayın.');
});

test('rpcHata: yetki, ağ ve teknik hatalarda genel Türkçe ileti; sunucu iç ayrıntısı sızmaz', () => {
  assert.equal(api.rpcHata({ code: '42501', message: 'permission denied for function egitim_ata' }), 'Bu işlem için yetkiniz yok.');
  assert.match(api.rpcHata(new TypeError('Failed to fetch')), /Bağlantı kurulamadı/);
  const teknik = api.rpcHata({ code: '42883', message: 'function egitim_x(uuid) does not exist' });
  assert.doesNotMatch(teknik, /function|egitim_x/);
  assert.match(api.rpcHata({ code: 'P0001', message: '' }), /Beklenmeyen/);
  assert.match(api.rpcHata(null), /Beklenmeyen/);
});

// ----- Sarmalayıcılar ile migration arasındaki sapmayı yakalar -----
const SQL = ['migration_v77.sql', 'migration_v84.sql', 'migration_v88.sql'].map((d) => readFileSync(new URL(`../supabase/${d}`, import.meta.url), 'utf8')).join('\n');
// Aynı işlev birden çok migration'da geçiyorsa SON tanım geçerlidir (sonraki migration öncekini değiştirir).
function sqlParametreleri(ad) {
  const hepsi = [...SQL.matchAll(new RegExp(`create (?:or replace )?function public\\.${ad}\\(([^)]*)\\)`, 'g'))];
  assert.ok(hepsi.length > 0, `migration_v77/v84/v88 içinde ${ad} yok`);
  return hepsi[hepsi.length - 1][1].split(',').map((x) => x.trim().split(/\s+/)[0]).filter(Boolean);
}

test('RPC tablosu: her sarmalayıcının işlev adı ve parametre adları migration_v77 / v84 / v88 ile aynı', () => {
  const adlar = Object.keys(api.RPC);
  assert.deepEqual(adlar.sort(), ['altBolumler', 'ata', 'atamaDegistir', 'atamaKapat', 'benim', 'ders', 'mentorListesi', 'mentorTamam', 'rapor', 'rozet', 'soruCevapla', 'soruSonraki',
    'tekrarAyarla', 'tekrarBasla', 'tekrarIsaretiIptal', 'tekrarIsaretle', 'tekrarOnizle', 'tekrarRaporu', 'tekrarlarim', 'testBaslat', 'testGonder', 'topluAta']);
  for (const k of adlar) assert.deepEqual(sqlParametreleri(api.RPC[k].ad), api.RPC[k].args, k);
});

test('RPC tablosundaki her işlev tarayıcı rolüne açıktır (authenticated execute)', () => {
  for (const k of Object.keys(api.RPC)) {
    const ad = api.RPC[k].ad;
    assert.match(SQL, new RegExp(`grant execute on function public\\.${ad}\\([^)]*\\) to authenticated`), `${ad}: authenticated yetkisi yok`);
  }
});
