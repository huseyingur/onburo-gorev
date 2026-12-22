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
