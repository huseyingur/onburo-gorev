/* Onay kuralları (saf). Sunucu aynı kuralı migration_v47'de zorlar; burası yalnızca düğmeleri gösterir / gizler. */
export const DURUM = { taslak: 'Onaya gönderilmedi', acik: 'Açık', kapali: 'Kapatıldı', bekliyor: 'Onay bekliyor', onaylandi: 'Onaylandı', geri: 'Geri gönderildi', iptal: 'İptal edildi' };
export const sira = p => (!p ? 1 : p.user_group === 'manager' ? 3 : p.role === 'admin' ? 4 : p.role === 'supervisor' ? 2 : 1);

/* me: profil; who: kontrolü yapanların profilleri */
export function onaylayabilir(me, who) {
  const mine = sira(me);
  if (mine < 2 || who.some(p => p?.id === me.id)) return false;
  const max = Math.max(1, ...who.map(sira));
  return mine > max || (mine === 4 && max === 4);
}
