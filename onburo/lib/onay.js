/* Onay kuralları (saf). Sunucu aynı kuralı migration_v73'te zorlar; burası yalnızca düğmeleri gösterir / gizler. */
export const DURUM = { taslak: 'Onaya gönderilmedi', acik: 'Açık', kapali: 'Kapatıldı', bekliyor: 'Onay bekliyor', onaylandi: 'Onaylandı', geri: 'Geri gönderildi', iptal: 'İptal edildi' };
export const sira = p => (!p ? 1 : p.user_group === 'manager' ? 3 : p.role === 'admin' ? 4 : p.role === 'supervisor' ? 2 : 1);

/* me: profil; who: kontrolü yapanların profilleri.
   Shift Leader, Süpervizör, Manager, Yönetici onaylar; kendi kontrolünü yalnızca Yönetici onaylayabilir (v73). */
export function onaylayabilir(me, who) {
  if (sira(me) < 2) return false;
  return me.user_group === 'admin' || !who.some(p => p?.id === me.id);
}
