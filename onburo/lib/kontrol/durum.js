/* Vardiya kontrolleri (saf): her satır "tamam" ya da "açık". Sunucu aynı kuralı migration_v82'de zorlar. */
const KAPATAN = new Set(['duzeltildi', 'onaylandi']); // takip: Düzeltildi / Sorun yok

export const voucherAcik = (row, t) => row.status !== 'ok' && !KAPATAN.has(t?.s);

export function voucherIlerleme(rows, track = {}) {
  const acik = rows.filter(r => voucherAcik(r, track[r.id]));
  return { tamam: rows.length - acik.length, toplam: rows.length, acik, sebepsiz: acik.filter(r => !track[r.id]?.note?.trim()) };
}

/* rec: reconcile() çıktısı. Onaysız oda için sebep istenmez; açık istisna ayrıca kapatılır */
export const kayitIlerleme = rec => ({ tamam: rec.confirmed, toplam: rec.total, acik: rec.missing, istisna: rec.openExceptions });

export function eksikIlerleme(items, entries, guncel) {
  const by = new Map(entries.map(e => [e.satir_key, e]));
  const sonuc = new Map((guncel || []).map(g => [g.key, g.sonuc]));
  const tamamMi = i => !!by.get(i.key)?.tamamlandi && (!guncel || sonuc.get(i.key) === 'dolu');
  const acik = items.filter(i => !tamamMi(i));
  return { tamam: items.length - acik.length, toplam: items.length, acik, sebepsiz: acik.filter(i => !by.get(i.key)?.neden?.trim()) };
}

/* Giriş kartı: operasyon gününün iptal olmayan en yeni kaydı; daha eski açık / geri gönderilmiş kayıt sayısı */
export function kartDurumu(kayitlar, opGunu) {
  const canli = kayitlar.filter(k => k.status !== 'iptal');
  const bugun = canli.filter(k => k.kontrol_tarihi === opGunu).sort((a, b) => String(b.created_at).localeCompare(String(a.created_at)))[0] || null;
  const yeni = !bugun || (bugun.status !== 'acik' && bugun.status !== 'geri'); // gönderilmiş kayıt varken sonraki vardiya yenisini açar
  return { bugun, yeni, eskiAcik: canli.filter(k => k.kontrol_tarihi < opGunu && (k.status === 'acik' || k.status === 'geri')).length };
}
