/* Eğitim içerik yazımı: taslak biçimi, doğrulama ve veritabanı çağrıları (saf mantık; Node'da test edilir).

   Taslak = bir ana bölümün tamamı, egitim_drafts.body içinde tutulur:
     { title, target_days, test_size,
       subsections: [{ id, title, blocks, questions: [{ id, text, test_only, correct, options: [{ id, text }] }] }] }

   validateTaslak kuralları supabase/migration_v70.sql içindeki egitim_valid_taslak ile AYNI olmalıdır; ikisi
   test/fixtures/egitim-taslak.json örnekleriyle birlikte sınanır. Birini değiştirirseniz ötekini ve örnekleri de değiştirin.
   Taslak EKSİK olabilir (seçenek yok, doğru cevap boş, soru metni boş ...): eksiksizlik yayın anında denetlenir
   (egitim_yayinla); yayinHatalari aynı denetimi yayından ÖNCE ekranda göstermek içindir, asıl denetim veritabanındadır.
   Uzunluk Unicode kod noktasıyla sayılır (SQL char_length = Array.from(s).length).
   Doğru cevaplar yalnızca yazarlara görünen bu taslak ve tablolarda durur; personelin ekranları bu dosyayı kullanmaz. */
import { GROUPS } from '../util.js';
import { cleanBlocks, validateBlocks } from '../wiki/blocks.js';

// Programı olabilen 8 pozisyon (Yönetici, Manager, Trainee, GR, Kort için program yok); migration_v70.sql'deki kısıtla aynı
const EGITIM_ANAHTARLARI = ['supervisor', 'shift_leader', 'receptionist', 'santralist', 'rezidans', 'bellboy', 'bellcaptain', 'buggy'];
export const EGITIM_GRUPLARI = EGITIM_ANAHTARLARI.map((key) => ({ key, label: GROUPS[key].label }));

export const TASLAK_LIMITS = {
  baslik: 120, // bölüm ve alt bölüm başlığı
  altBolum: 30,
  soru: 60, // bir alt bölümdeki en çok soru
  soruMetni: 500,
  secenek: 5,
  secenekMetni: 300,
  secenekId: 20,
  hedefGunEnAz: 1,
  hedefGunEnCok: 365,
  testEnAz: 10,
  testEnCok: 15,
  // Veritabanı sınırı 1 MiB (jsonb metni, boşluklu yazılır); JSON.stringify daha sıkı yazar, bu yüzden pay bırakılır
  bayt: 900000,
};

const L = TASLAK_LIMITS;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const uzunluk = (s) => Array.from(s).length;
const duzNesne = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const tamSayi = (v, en, ek) => typeof v === 'number' && Number.isInteger(v) && v >= en && v <= ek;
const kirp = (v) => (typeof v === 'string' ? v.trim() : v);

// ----- yeni öğeler -----

// Küçük harfli uuid (veritabanı büyük harfli kimliği kabul etmez)
export const yeniId = () => globalThis.crypto.randomUUID();

export const bosTaslak = (title = '') => ({ title, target_days: 7, test_size: 10, subsections: [] });
export const yeniAltBolum = () => ({ id: yeniId(), title: '', blocks: [], questions: [] });
export const yeniSecenek = () => ({ id: yeniId().slice(0, 8), text: '' });
export const yeniSoru = () => ({ id: yeniId(), text: '', test_only: false, correct: null, options: [yeniSecenek(), yeniSecenek()] });

// ----- doğrulama -----

function secenekHatasi(o) {
  if (!duzNesne(o)) return 'seçenek geçersiz.';
  if (typeof o.id !== 'string' || uzunluk(o.id) < 1 || uzunluk(o.id) > L.secenekId) return 'seçenek kimliği geçersiz.';
  if (typeof o.text !== 'string') return 'seçenek metni metin olmalı.';
  if (uzunluk(o.text) > L.secenekMetni) return `seçenek metni en çok ${L.secenekMetni} karakter olabilir.`;
  return null;
}

// Hata, "soru" öneki olmadan döner; çağıran öne alt bölüm ve soru numarasını ekler.
function soruHatasi(q) {
  if (!duzNesne(q)) return 'soru geçersiz.';
  if (typeof q.id !== 'string' || !UUID_RE.test(q.id)) return 'soru kimliği geçersiz.';
  if (typeof q.text !== 'string') return 'soru metni metin olmalı.';
  if (uzunluk(q.text) > L.soruMetni) return `soru metni en çok ${L.soruMetni} karakter olabilir.`;
  if (typeof q.test_only !== 'boolean') return '"Yalnızca testte" seçimi geçersiz.';
  if (q.correct !== undefined && q.correct !== null) {
    if (typeof q.correct !== 'string' || uzunluk(q.correct) > L.secenekId) return 'doğru seçenek geçersiz.';
  }
  if (!Array.isArray(q.options)) return 'seçenekler bir liste olmalı.';
  if (q.options.length > L.secenek) return `en çok ${L.secenek} seçenek olabilir.`;
  for (const o of q.options) {
    const h = secenekHatasi(o);
    if (h) return h;
  }
  return null;
}

function altBolumHatasi(s, i) {
  const on = `Alt bölüm ${i}`;
  if (!duzNesne(s)) return `${on}: alt bölüm geçersiz.`;
  if (typeof s.id !== 'string' || !UUID_RE.test(s.id)) return `${on}: alt bölüm kimliği geçersiz.`;
  if (typeof s.title !== 'string') return `${on}: başlık metin olmalı.`;
  if (uzunluk(s.title) > L.baslik) return `${on}: başlık en çok ${L.baslik} karakter olabilir.`;
  const b = validateBlocks(s.blocks);
  if (!b.ok) return `${on}: ${b.error}`;
  if (!Array.isArray(s.questions)) return `${on}: sorular bir liste olmalı.`;
  if (s.questions.length > L.soru) return `${on}: en çok ${L.soru} soru olabilir.`;
  for (let k = 0; k < s.questions.length; k++) {
    const h = soruHatasi(s.questions[k]);
    if (h) return `${on}, soru ${k + 1}: ${h}`;
  }
  return null;
}

// { ok: true } | { ok: false, error }. Yalnızca biçim ve üst sınırlar; eksiksizlik için yayinHatalari.
export function validateTaslak(t) {
  const hata = (error) => ({ ok: false, error });
  if (!duzNesne(t)) return hata('Taslak geçersiz.');
  if (typeof t.title !== 'string') return hata('Bölüm başlığı metin olmalı.');
  if (uzunluk(t.title) > L.baslik) return hata(`Bölüm başlığı en çok ${L.baslik} karakter olabilir.`);
  if (!tamSayi(t.target_days, L.hedefGunEnAz, L.hedefGunEnCok)) return hata(`Hedef süre ${L.hedefGunEnAz} ile ${L.hedefGunEnCok} gün arasında olmalı.`);
  if (!tamSayi(t.test_size, L.testEnAz, L.testEnCok)) return hata(`Test soru sayısı ${L.testEnAz} ile ${L.testEnCok} arasında olmalı.`);
  if (!Array.isArray(t.subsections)) return hata('Alt bölümler bir liste olmalı.');
  if (t.subsections.length > L.altBolum) return hata(`En çok ${L.altBolum} alt bölüm olabilir.`);
  for (let i = 0; i < t.subsections.length; i++) {
    const h = altBolumHatasi(t.subsections[i], i + 1);
    if (h) return hata(h);
  }
  return { ok: true };
}

// Taslaktaki tüm sorular (yalnızca testte olanlar dahil); biçimi bozuk girdide güvenli biçimde sayar.
export function havuzSayisi(t) {
  if (!duzNesne(t) || !Array.isArray(t.subsections)) return 0;
  return t.subsections.reduce((n, s) => n + (duzNesne(s) && Array.isArray(s.questions) ? s.questions.length : 0), 0);
}

// Kayıttan önce temizlik: metinler kırpılır, boş bloklar ve adımlar atılır, bilinmeyen anahtarlar düşer, doğru cevabı olmayan
// sorunun `correct` alanı null olur. Eksik sorular ve seçenekler (taslak olarak) korunur. Girdi değişmez; biçimi bozuk girdi
// olduğu gibi döner (validateTaslak onu eler).
export function temizleTaslak(t) {
  if (!duzNesne(t)) return t;
  const secenek = (o) => (duzNesne(o) ? { id: o.id, text: kirp(o.text) } : o);
  const soru = (q) => (duzNesne(q)
    ? { id: q.id, text: kirp(q.text), test_only: q.test_only, correct: q.correct === undefined ? null : q.correct, options: Array.isArray(q.options) ? q.options.map(secenek) : q.options }
    : q);
  const altBolum = (s) => (duzNesne(s)
    ? { id: s.id, title: kirp(s.title), blocks: Array.isArray(s.blocks) ? cleanBlocks(s.blocks) : s.blocks, questions: Array.isArray(s.questions) ? s.questions.map(soru) : s.questions }
    : s);
  return {
    title: kirp(t.title),
    target_days: t.target_days,
    test_size: t.test_size,
    subsections: Array.isArray(t.subsections) ? t.subsections.map(altBolum) : t.subsections,
  };
}

// Kaydedilecek gövde veritabanı sınırını aşacak mı (aşarsa kayıt veritabanında reddedilir; bu, sorunu kayıttan önce söyler)
export function taslakBoyutuAsiyor(t) {
  return new TextEncoder().encode(JSON.stringify(t)).length > L.bayt;
}

// Yayından önce eksik listesi. egitim_yayinla ile aynı denetim ve aynı mesajlar, aynı sırayla; boş liste = yayınlanabilir.
// Denetim, kaydedilecek (temizlenmiş) taslak üzerinde yapılır. Biçimi bozuk taslakta tek madde (biçim hatası) döner.
// Başka bölümle kimlik çakışması yalnızca veritabanında denetlenebilir (bu işlev onu bilmez).
export function yayinHatalari(taslak) {
  const t = temizleTaslak(taslak);
  const bicim = validateTaslak(t);
  if (!bicim.ok) return [bicim.error];
  const hatalar = [];
  const altIds = [];
  const soruIds = [];
  let havuz = 0;
  if (t.title === '') hatalar.push('Bölüm başlığı boş.');
  if (t.subsections.length === 0) hatalar.push('En az bir alt bölüm gerekli.');
  t.subsections.forEach((s, i) => {
    const si = i + 1;
    altIds.push(s.id);
    if (s.title === '') hatalar.push(`Alt bölüm ${si}: başlık boş.`);
    if (!s.blocks.some((b) => b.type === 'text' || b.type === 'steps')) hatalar.push(`Alt bölüm ${si}: dersin en az bir metin veya adımlar bloğu olmalı.`);
    const normal = s.questions.filter((q) => q.test_only === false).length;
    if (normal < 3 || normal > 5) hatalar.push(`Alt bölüm ${si}: yalnızca testte olmayan soru sayısı 3 ile 5 arasında olmalı (şimdi ${normal}).`);
    havuz += s.questions.length;
    s.questions.forEach((q, k) => {
      const on = `Alt bölüm ${si}, soru ${k + 1}: `;
      soruIds.push(q.id);
      const n = q.options.length;
      if (q.text === '') hatalar.push(`${on}soru metni boş.`);
      if (n < 2 || n > 5) hatalar.push(`${on}seçenek sayısı 2 ile 5 arasında olmalı (şimdi ${n}).`);
      if (q.options.some((o) => o.text === '')) hatalar.push(`${on}seçenek metni boş.`);
      if (n > new Set(q.options.map((o) => o.text)).size) hatalar.push(`${on}seçenek metinleri tekrarlı.`);
      if (n > new Set(q.options.map((o) => o.id)).size) hatalar.push(`${on}seçenek kimlikleri tekrarlı.`);
      if (q.correct === null || !q.options.some((o) => o.id === q.correct)) hatalar.push(`${on}doğru seçenek seçilmemiş veya seçenekler arasında yok.`);
    });
  });
  if (new Set(altIds).size < altIds.length || new Set(soruIds).size < soruIds.length) hatalar.push('Kimlikler tekrarlı (alt bölüm veya soru).');
  if (havuz < t.test_size) hatalar.push(`Soru havuzu (${havuz}) test soru sayısından (${t.test_size}) az; en az ${t.test_size} soru gerekli.`);
  return hatalar;
}

// ----- veritabanı çağrıları (db = Supabase istemcisi; testlerde test/helpers/fake-db.mjs) -----
// Veritabanı hatası olduğu gibi fırlatılır (errText okur); yerel hatalar Error + code ile ('invalid' | 'conflict').

function kodluHata(code, message) {
  const e = new Error(message);
  e.code = code;
  return e;
}

const durum = (error) => (error ? { ok: false, error } : { ok: true });

// Bölümün taslağını açar: varsa mevcut taslak, yoksa yayındaki içerikten kurulur (egitim_taslak_ac). Damga METİN olarak kalır
// (Date'e çevrilirse mikrosaniye kaybolur ve iyimser kilit tutmaz). → { body, updatedAt }
export async function taslakAc({ db, sectionId }) {
  const ac = await db.rpc('egitim_taslak_ac', { p_section: sectionId });
  if (ac.error) throw ac.error;
  const { data, error } = await db.from('egitim_drafts').select('body, updated_at').eq('section_id', sectionId).single();
  if (error) throw error;
  if (!data) throw new Error('Taslak bulunamadı.');
  return { body: data.body, updatedAt: data.updated_at };
}

// Taslağı kaydeder; kayıttan önce temizlenir ve doğrulanır. expectedUpdatedAt düzenleyicinin elindeki damgadır.
// Aynı damgalı satır yoksa (başkası araya girdi) 0 satır döner → Error(code='conflict'). Başarıda yeni damga (metin) döner.
export async function taslakKaydet({ db, sectionId, body, expectedUpdatedAt }) {
  const temiz = temizleTaslak(body);
  const k = validateTaslak(temiz);
  if (!k.ok) throw kodluHata('invalid', k.error);
  if (taslakBoyutuAsiyor(temiz)) throw kodluHata('invalid', 'Taslak çok büyük; dersleri veya soruları kısaltın ya da bölümü ikiye bölün.');
  const { data, error } = await db.from('egitim_drafts')
    .update({ body: temiz })
    .eq('section_id', sectionId).eq('updated_at', expectedUpdatedAt)
    .select('updated_at');
  if (error) throw error;
  if (!data || data.length === 0) throw kodluHata('conflict', 'Taslak değişmiş; sayfayı yenileyin.');
  return data[0].updated_at;
}

// Taslağı yayınlar (egitim_yayinla). Eksik varsa veritabanı "Yayınlanamadı:" ve satır satır eksikleri hata olarak verir.
// → { ok: true } | { ok: false, error }
export async function yayinla({ db, sectionId, expectedUpdatedAt }) {
  const { error } = await db.rpc('egitim_yayinla', { p_section: sectionId, p_expected_updated_at: expectedUpdatedAt });
  return durum(error);
}

// → { ok: true, programId } | { ok: false, error }
export async function kopyala({ db, fromGroup, toGroup }) {
  const { data, error } = await db.rpc('egitim_program_kopyala', { p_from_group: fromGroup, p_to_group: toGroup });
  return error ? { ok: false, error } : { ok: true, programId: data };
}

// → { ok: true, id } | { ok: false, error }
export async function programOlustur({ db, group, name = '' }) {
  const { data, error } = await db.rpc('egitim_program_olustur', { p_group: group, p_name: name });
  return error ? { ok: false, error } : { ok: true, id: data };
}

export async function programArsivle({ db, programId }) {
  const { error } = await db.rpc('egitim_program_arsivle', { p_program: programId });
  return durum(error);
}

// → { ok: true, id } | { ok: false, error }
export async function bolumOlustur({ db, programId, title }) {
  const { data, error } = await db.rpc('egitim_bolum_olustur', { p_program: programId, p_title: title });
  return error ? { ok: false, error } : { ok: true, id: data };
}

// order: programdaki arşivsiz tüm bölümlerin kimlikleri, yeni sırayla
export async function bolumSirala({ db, programId, order }) {
  const { error } = await db.rpc('egitim_bolum_sirala', { p_program: programId, p_order: order });
  return durum(error);
}

export async function bolumArsivle({ db, sectionId }) {
  const { error } = await db.rpc('egitim_bolum_arsivle', { p_section: sectionId });
  return durum(error);
}
