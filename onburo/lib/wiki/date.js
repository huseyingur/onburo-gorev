/* Bilgi Merkezi tarih gösterimi: otel saatine göre "12 Aralık 2026"; boş veya bozuk girdide "—". */
import { TZ } from '../util.js';

export function tarih(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toLocaleDateString('tr-TR', { day: 'numeric', month: 'long', year: 'numeric', timeZone: TZ });
}
