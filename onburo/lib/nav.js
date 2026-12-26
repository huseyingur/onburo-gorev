/* Yan menü blokları (saf): bir gruptaki sayfaları sırayı koruyarak, art arda aynı alt bölümü (sub) paylaşanları tek blokta toplar. */
export function navBlocks(keys, pages, group) {
  const blocks = [];
  for (const k of keys) {
    const p = pages[k];
    if (!p || p.group !== group) continue;
    const sub = p.sub || null;
    const last = blocks[blocks.length - 1];
    if (last && last.sub === sub) last.keys.push(k); else blocks.push({ sub, keys: [k] });
  }
  return blocks;
}

// Birbirine yakın sayfalar menüde tek öğedir; sayfanın üstünde sekmeyle geçilir (adresler ve yetkiler değişmez)
export const FAMILIES = [
  { label: 'Bugün', short: 'Bugün', tabs: { mine: 'Benim', shift: 'Tüm ekip' } },
  { label: 'Devir', short: 'Devir', tabs: { handover: 'Notlar', kapat: 'Vardiyayı kapat', ozet: 'Özet' } },
  { label: 'Operasyon', short: 'Operasyon', tabs: { ops: 'Haftalık', groups: 'Gruplar' } },
  { label: 'Bilgi', short: 'Bilgi', tabs: { bilgi: 'Duyurular', wiki: 'Bilgi Merkezi' } },
];
export const familyOf = key => FAMILIES.find(f => key in f.tabs) || null;
export const membersOf = (key, keys) => { const f = familyOf(key); return f ? Object.keys(f.tabs).filter(k => keys.includes(k)) : [key]; };
// Menüde yalnızca ailenin görülebilen ilk sayfası durur
export const menuKeys = keys => keys.filter(k => membersOf(k, keys)[0] === k);
