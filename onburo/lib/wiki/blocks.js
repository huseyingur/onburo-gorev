/* Bilgi Merkezi sayfa blokları: doğrulama, temizleme ve küçük yardımcılar (saf fonksiyonlar, Node'da test edilir).

   Doğrulama kuralları supabase/migration_v58.sql içindeki wiki_valid_blocks ile AYNI olmalıdır; ikisi
   test/fixtures/wiki-blocks.json örnekleriyle birlikte sınanır. Birini değiştirirseniz ötekini ve örnekleri de değiştirin.
   Ortak kurallar: uzunluk Unicode kod noktasıyla sayılır (SQL char_length = Array.from(s).length); metinler boş olamaz;
   fazladan anahtarlar yok sayılır; video yalnızca https:// ve yalnızca yazdırılabilir ASCII (boşluk ve kullanıcı:parola@ yok);
   resim yolu yalnızca küçük harfli <uuid>.jpg. */

export const BLOCK_TYPES = ['text', 'heading', 'steps', 'warning', 'image', 'video'];

export const BLOCK_LIMITS = {
  blocks: 100, // bir sayfadaki en çok blok
  text: 5000, // text ve warning metni
  heading: 120,
  steps: 30, // bir adım listesindeki en çok adım
  stepItem: 500,
  caption: 200,
  url: 500,
};

// SQL: (e ->> 'path') ~ '^…\.jpg$' (büyük/küçük harf duyarlı)
export const IMAGE_PATH_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jpg$/;
// SQL: (e ->> 'url') ~* '^https://[a-z0-9.:_-]+([/?#][!-~]*)?$' (büyük/küçük harf duyarsız). g/y bayrağı yok: test() durum tutmaz.
export const VIDEO_URL_RE = /^https:\/\/[a-z0-9.:_-]+([/?#][!-~]*)?$/i;

const uzunluk = (s) => Array.from(s).length;
const metin = (v) => (typeof v === 'string' ? v : '');
const kirp = (v) => (typeof v === 'string' ? v.trim() : '');

// Tek bir metin alanı için hata metni (geçerliyse null).
function metinHatasi(v, ad, en) {
  if (typeof v !== 'string') return `${ad} yazın.`;
  const n = uzunluk(v);
  if (n < 1) return `${ad} boş olamaz.`;
  if (n > en) return `${ad} en çok ${en} karakter olabilir (şu an ${n}).`;
  return null;
}

// Tek blok için hata metni (geçerliyse null). `switch` kullanılır: 'constructor' gibi adlar tür sayılmaz.
function blokHatasi(e) {
  if (e === null || typeof e !== 'object' || Array.isArray(e)) return 'Blok geçersiz.';
  switch (e.type) {
    case 'text':
    case 'warning':
      return metinHatasi(e.text, e.type === 'text' ? 'Metin' : 'Uyarı metni', BLOCK_LIMITS.text);
    case 'heading':
      return metinHatasi(e.text, 'Başlık', BLOCK_LIMITS.heading);
    case 'steps': {
      if (!Array.isArray(e.items) || e.items.length < 1) return 'En az bir adım yazın.';
      if (e.items.length > BLOCK_LIMITS.steps) return `En çok ${BLOCK_LIMITS.steps} adım olabilir.`;
      for (let i = 0; i < e.items.length; i++) {
        const h = metinHatasi(e.items[i], `${i + 1}. adım`, BLOCK_LIMITS.stepItem);
        if (h) return h;
      }
      return null;
    }
    case 'image': {
      if (typeof e.path !== 'string' || !IMAGE_PATH_RE.test(e.path)) return 'Fotoğraf geçersiz; yeniden yükleyin.';
      if (e.caption !== undefined) {
        if (typeof e.caption !== 'string') return 'Fotoğraf açıklaması metin olmalı.';
        if (uzunluk(e.caption) > BLOCK_LIMITS.caption) return `Fotoğraf açıklaması en çok ${BLOCK_LIMITS.caption} karakter olabilir.`;
      }
      return null;
    }
    case 'video': {
      if (typeof e.url !== 'string' || uzunluk(e.url) > BLOCK_LIMITS.url || !VIDEO_URL_RE.test(e.url)) {
        return `Geçerli bir https:// bağlantısı yazın (boşluksuz, en çok ${BLOCK_LIMITS.url} karakter).`;
      }
      return null;
    }
    default:
      return 'Bilinmeyen blok türü.';
  }
}

// { ok: true } | { ok: false, error } — hata, hatalı bloğun sırasıyla başlar ("2. blok: …").
export function validateBlocks(blocks) {
  if (!Array.isArray(blocks)) return { ok: false, error: 'Bloklar bir liste olmalı.' };
  if (blocks.length > BLOCK_LIMITS.blocks) return { ok: false, error: `En çok ${BLOCK_LIMITS.blocks} blok olabilir.` };
  for (let i = 0; i < blocks.length; i++) {
    const h = blokHatasi(blocks[i]);
    if (h) return { ok: false, error: `${i + 1}. blok: ${h}` };
  }
  return { ok: true };
}

// Boş blokları ve boş adımları atar, metinleri kırpar, bilinmeyen anahtarları düşürür; yeni dizi döner (girdi değişmez).
export function cleanBlocks(blocks) {
  if (!Array.isArray(blocks)) return [];
  const out = [];
  for (const b of blocks) {
    if (b === null || typeof b !== 'object' || Array.isArray(b)) continue;
    switch (b.type) {
      case 'text':
      case 'heading':
      case 'warning': {
        const text = kirp(b.text);
        if (text) out.push({ type: b.type, text });
        break;
      }
      case 'steps': {
        const items = (Array.isArray(b.items) ? b.items : []).map(kirp).filter(Boolean);
        if (items.length) out.push({ type: 'steps', items });
        break;
      }
      case 'image': {
        const path = kirp(b.path);
        if (!path) break;
        const blok = { type: 'image', path };
        if (typeof b.caption === 'string') blok.caption = b.caption.trim();
        out.push(blok);
        break;
      }
      case 'video': {
        const url = kirp(b.url);
        if (url) out.push({ type: 'video', url });
        break;
      }
      default:
        break;
    }
  }
  return out;
}

// Düzenleyicide "Ekle" düğmesi için boş blok. Adımlar tek boş adımla başlar.
export function newBlock(type) {
  switch (type) {
    case 'text':
    case 'heading':
    case 'warning':
      return { type, text: '' };
    case 'steps':
      return { type: 'steps', items: [''] };
    case 'image':
      return { type: 'image', path: '', caption: '' };
    case 'video':
      return { type: 'video', url: '' };
    default:
      throw new Error(`Bilinmeyen blok türü: ${String(type)}`);
  }
}

// Kırpılmış adres VIDEO_URL_RE'ye ve uzunluk sınırına uyuyorsa o adres, değilse null. Bağlantı yalnızca bununla çizilir.
export function safeVideoUrl(url) {
  if (typeof url !== 'string') return null;
  const u = url.trim();
  return uzunluk(u) <= BLOCK_LIMITS.url && VIDEO_URL_RE.test(u) ? u : null;
}

// Aranabilir düz metin. Video adresi ve fotoğraf yolu aranmaz.
export function blockText(block) {
  if (block === null || typeof block !== 'object') return '';
  switch (block.type) {
    case 'text':
    case 'heading':
    case 'warning':
      return metin(block.text);
    case 'steps':
      return Array.isArray(block.items) ? block.items.filter((s) => typeof s === 'string').join('\n') : '';
    case 'image':
      return metin(block.caption);
    default:
      return '';
  }
}

// Başlık + tüm blok metinleri, '\n' ile; boş parçalar atlanır.
export function pageText(page) {
  if (page === null || typeof page !== 'object') return '';
  const parcalar = [metin(page.title), ...(Array.isArray(page.blocks) ? page.blocks : []).map(blockText)];
  return parcalar.filter((s) => s !== '').join('\n');
}

// Bloklardaki fotoğraf yolları: tekrarsız, ilk görülme sırasıyla.
export function imagePaths(blocks) {
  const yollar = [];
  for (const b of Array.isArray(blocks) ? blocks : []) {
    if (b && b.type === 'image' && typeof b.path === 'string' && b.path && !yollar.includes(b.path)) yollar.push(b.path);
  }
  return yollar;
}

// Listede bir öğeyi yukarı (-1) veya aşağı (1) taşır; yeni dizi döner. Sınır dışıysa aynı sıralı kopya.
export function moveItem(list, index, dir) {
  const kopya = list.slice();
  const j = index + dir;
  if ((dir === -1 || dir === 1) && Number.isInteger(index) && index >= 0 && index < kopya.length && j >= 0 && j < kopya.length) {
    [kopya[index], kopya[j]] = [kopya[j], kopya[index]];
  }
  return kopya;
}

// Personelin göreceği sayfalar: yalnızca archived_at === null olanlar. Alan eksikse (seçilmemişse) satır GÖSTERİLMEZ (güvenli varsayılan).
export function visiblePages(pages) {
  return Array.isArray(pages) ? pages.filter((p) => p && p.archived_at === null) : [];
}
