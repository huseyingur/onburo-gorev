// "Bugün" sayfasının saf kuralları: geciken / açık / tamamlanan ayrımı ve "Yeni" işareti
import { zonedIso } from './util.js';

const due = t => (t.due_at ? new Date(t.due_at).getTime() : Infinity);
export const isLate = (t, now = new Date()) => t.status === 'open' && due(t) < now.getTime();
// Elle eklenen görev yalnızca ilk 8 saat "Yeni" sayılır
export const isFresh = (t, now = new Date()) => t.status === 'open' && !t.template_id && !t.group_id
  && !!t.created_at && now.getTime() - new Date(t.created_at).getTime() < 8 * 3600e3;
export function splitToday(tasks, now = new Date()) {
  const late = tasks.filter(t => isLate(t, now)).sort((a, b) => due(a) - due(b));
  return { late, open: tasks.filter(t => t.status === 'open' && !isLate(t, now)), done: tasks.filter(t => t.status === 'done') };
}
// Operasyon günü 08:00'de başlar (Kıbrıs saati)
export const opDayStartIso = opDay => new Date(zonedIso(opDay, '08:00')).toISOString();
