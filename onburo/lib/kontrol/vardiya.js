/* Kontrolün yazılacağı gün ve vardiya (saf). Kural veritabanındaki vardiya_an() ile aynı: A 08-16, B 16-24, C 00-08 (C önceki günün) */
const SAAT = new Intl.DateTimeFormat('en-CA', { timeZone: 'Europe/Nicosia', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', hourCycle: 'h23' });
const SIRA = ['A', 'B', 'C'];

function vardiyaAn(ms) {
  const p = Object.fromEntries(SAAT.formatToParts(ms).map(x => [x.type, x.value]));
  const h = Number(p.hour);
  const d = new Date(`${p.year}-${p.month}-${p.day}T12:00:00Z`);
  if (h < 8) d.setUTCDate(d.getUTCDate() - 1);
  return { gun: d.toISOString().slice(0, 10), vardiya: h < 8 ? 'C' : h < 16 ? 'A' : 'B' };
}

/* İçinde bulunulan vardiya ve önceki iki vardiya, yenisi önce */
export function vardiyaSecenekleri(now = Date.now()) {
  const out = [vardiyaAn(now)];
  while (out.length < 3) {
    const { gun, vardiya } = out[out.length - 1];
    const i = SIRA.indexOf(vardiya);
    const d = new Date(`${gun}T12:00:00Z`);
    if (i === 0) d.setUTCDate(d.getUTCDate() - 1);
    out.push({ gun: d.toISOString().slice(0, 10), vardiya: SIRA[(i + 2) % 3] });
  }
  return out;
}

/* Seçim listesi. istenen: Vardiyayı Kapat bağlantısından gelen { gun, vardiya }; seçili gelir, listede yoksa eklenir */
export function vardiyaListesi(istenen, now = Date.now()) {
  const list = vardiyaSecenekleri(now);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(istenen?.gun) || !SIRA.includes(istenen?.vardiya)) return { list, secili: list[0] };
  let secili = list.find(x => x.gun === istenen.gun && x.vardiya === istenen.vardiya);
  if (!secili) { secili = { gun: istenen.gun, vardiya: istenen.vardiya }; list.push(secili); }
  return { list, secili };
}
