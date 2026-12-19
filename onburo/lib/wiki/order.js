/* Bilgi Merkezi sayfa sırası (saf fonksiyon, Node'da test edilir). */

const baslikSirasi = (a, b) => String(a.title ?? '').localeCompare(String(b.title ?? ''), 'tr');

// Aynı kategorideki yayındaki sayfalar arasında bir satırı yukarı (-1) veya aşağı (1) taşır.
// Sonuç yalnızca değişen satırlardır: [{ id, sort_order }]. Sıra numaraları 0..n-1'e sıkıştırılır.
// Başka kategorinin ve arşivdeki satırlara dokunulmaz. Eşit numarada başlığa göre sıralanır.
export function moveInCategory(pages, id, dir) {
  if (!Array.isArray(pages) || (dir !== -1 && dir !== 1)) return [];
  const hedef = pages.find((p) => p.id === id);
  if (!hedef || hedef.archived_at) return [];
  const liste = pages
    .filter((p) => p.category === hedef.category && !p.archived_at)
    .sort((a, b) => (a.sort_order - b.sort_order) || baslikSirasi(a, b));
  const i = liste.findIndex((p) => p.id === id);
  const j = i + dir;
  if (j < 0 || j >= liste.length) return [];
  [liste[i], liste[j]] = [liste[j], liste[i]];
  const degisen = [];
  liste.forEach((p, k) => { if (p.sort_order !== k) degisen.push({ id: p.id, sort_order: k }); });
  return degisen;
}
