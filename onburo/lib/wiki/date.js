/* Bilgi Merkezi tarih gösterimi: otel saatine göre "12 Aralık 2026"; boş veya bozuk girdide "—". */
import { TZ } from '../util.js';

export function tarih(iso) {
  if (!iso) return '—';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '—';
  return d.toLocaleDateString('tr-TR', { day: 'numeric', month: 'long', year: 'numeric', timeZone: TZ });
}

// "14 Aralık 2026 01:20" (otel saati)
export function tarihSaat(iso) {
  const gun = tarih(iso);
  if (gun === '—') return gun;
  const saat = new Date(iso).toLocaleTimeString('tr-TR', { hour: '2-digit', minute: '2-digit', hourCycle: 'h23', timeZone: TZ });
  return `${gun} ${saat}`;
}
