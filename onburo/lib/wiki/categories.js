/* Bilgi Merkezi kategorileri. Anahtarlar SQL'deki check listesiyle (migration_v58.sql: wiki_pages.category) aynı olmalı;
   test/wiki-blocks.test.mjs ikisini karşılaştırır. Sıra: listelerde ve aramada eşitlik bozmada bu sıra kullanılır. */

export const WIKI_CATEGORIES = [
  { key: 'acil', label: 'Acil durum', one: 'Acil durum' },
  { key: 'prosedur', label: 'Prosedürler', one: 'Prosedür' },
  { key: 'nasil', label: 'Nasıl yapılır', one: 'Nasıl yapılır' },
  { key: 'gorev', label: 'Görev tanımları', one: 'Görev tanımı' },
  { key: 'otel', label: 'Otel bilgileri', one: 'Otel bilgisi' },
  { key: 'kalici', label: 'Kalıcı duyurular', one: 'Kalıcı duyuru' },
];

// Bir sayfanın kategorisinin tekil adı ("Prosedür"). Bilinmeyen anahtarda anahtarın kendisi, boşta ''.
export function categoryLabel(key) {
  const k = WIKI_CATEGORIES.find((x) => x.key === key);
  return k ? k.one : typeof key === 'string' ? key : '';
}

// Kategorinin sırası; bilinmeyen kategori en sonda.
export function categoryIndex(key) {
  const i = WIKI_CATEGORIES.findIndex((x) => x.key === key);
  return i === -1 ? WIKI_CATEGORIES.length : i;
}
