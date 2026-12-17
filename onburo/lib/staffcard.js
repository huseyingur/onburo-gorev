/* Personel kartı hesapları (tarihler "YYYY-AA-GG" metnidir; saat dilimi kayması olmaz) */
const parts = iso => iso.split('-').map(Number);
export const fmtFull = iso => (iso ? iso.split('-').reverse().join('.') : '—');
export function seniority(hired, today) {
  if (!hired) return '';
  const [y1, m1, d1] = parts(hired), [y2, m2, d2] = parts(today);
  const m = (y2 - y1) * 12 + (m2 - m1) - (d2 < d1 ? 1 : 0);
  if (m < 0) return '';
  const y = Math.floor(m / 12), mm = m % 12;
  return y || mm ? [y && `${y} yıl`, mm && `${mm} ay`].filter(Boolean).join(' ') : '1 aydan az';
}
export function age(birth, today) {
  if (!birth) return null;
  const [y1, m1, d1] = parts(birth), [y2, m2, d2] = parts(today);
  return y2 - y1 - (m2 < m1 || (m2 === m1 && d2 < d1) ? 1 : 0);
}
export function daysToBirthday(birth, today) {
  if (!birth) return null;
  const [, bm, bd] = parts(birth), [ty, tm, td] = parts(today);
  const t0 = Date.UTC(ty, tm - 1, td);
  let next = Date.UTC(ty, bm - 1, bd);
  if (next < t0) next = Date.UTC(ty + 1, bm - 1, bd);
  return Math.round((next - t0) / 864e5);
}
