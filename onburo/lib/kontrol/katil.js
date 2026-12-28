/* Aynı kontrol tarihinde açık kayıt varsa hangisi önerilir? Seçilen vardiyanınki öncelikli; yoksa en yenisi (liste yeni -> eski). */
export function ayniTarihSec(list, v) {
  if (!list.length) return null;
  const ayni = list.find(k => k.vardiya_gunu === v.gun && k.vardiya === v.vardiya);
  return { kayit: ayni || list[0], ayniVardiya: !!ayni };
}
