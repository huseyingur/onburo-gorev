/* Voucher dosyaları yeniden yüklenince takip ve notlar aynı oda + voucher no satırına taşınır */
const anahtar = r => `${r.room_no || ''}|${r.voucher_no || ''}`;

export function tasiTakip(eskiRows, eskiTrack, yeniRows) {
  const kuyruk = new Map();
  for (const r of eskiRows) {
    const k = anahtar(r);
    if (!kuyruk.has(k)) kuyruk.set(k, []);
    kuyruk.get(k).push(eskiTrack[r.id]);
  }
  const out = {};
  for (const r of yeniRows) {
    const t = kuyruk.get(anahtar(r))?.shift();
    if (t) out[r.id] = t;
  }
  return out;
}

/* Takip güncellemesinde yalnız değişen sütun yazılır: ekrandaki eski kopya başkasının yazdığını ezmesin */
export const takipKolonlari = p => ({ ...('s' in p && { takip_durumu: p.s || null }), ...('note' in p && { note: p.note || '' }) });
