'use client';
import { todayStr, opDayStr, addDays, SHIFT_END, GROUPS } from '../lib/util';

export const SHIFTS = { A: 'A Vardiyası (08:00-16:00)', B: 'B Vardiyası (16:00-00:00)', C: 'C Vardiyası (gece: ertesi gün 00:01-08:00)' };
export const SHIFT_NAME = k => SHIFTS[k].split(' (')[0];
export const SHIFT_SHORT = { A: 'A · 08–16', B: 'B · 16–24', C: 'C · 00–08' };
export const NIGHT_HINT = 'C vardiyası gecedir: ertesi gün 00:01–08:00.';
// Yeni görevin varsayılan son tarihi: seçili vardiyanın bitişi (C: sıradaki 08:00)
export const autoDue = (shift, tomorrow) => {
  const day = tomorrow ? addDays(todayStr(), 1) : shift === 'C' ? addDays(opDayStr(), 1) : todayStr();
  return `${day}T${SHIFT_END[shift]}`;
};
export const nameOf = p => p.full_name || p.username;
export const lower = s => String(s || '').toLocaleLowerCase('tr');
export const initials = n => String(n || '').trim().split(/\s+/).filter(Boolean).map((w, i, a) => (i === 0 || i === a.length - 1 ? w[0] : '')).join('').toLocaleUpperCase('tr').slice(0, 2);
export const goto = k => { window.location.hash = k; };
export const groupName = p => GROUPS[p.user_group]?.label || GROUPS[p.role]?.label || p.role;
export const DAYS = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
export const REPEATS = { none: 'Tek seferlik', daily: 'Her gün', weekly: 'Haftanın belirli günleri', monthly_first: 'Her ayın ilk günü', monthly_last: 'Her ayın son günü' };
const CAT_COLORS = { 'Operasyon': '#1f5bc4', 'İdari': '#c62828', 'Checklist': '#2e7d32', 'Yönetim': '#6a1b9a', 'Grup': '#00838f' };
export const KINDS = { normal: 'Normal görev', cash_handover: 'Kasa devri' };
export const isChecklist = (c, t) => c.catList.find(k => k.id === t.category_id)?.name === 'Checklist';
export const isTrace = (c, t) => c.catList.find(k => k.id === t.category_id)?.name === 'Trace';
/* Görev formlarında seçilebilen kategoriler: Trace yalnızca kendi bölümünden girilir */
export const taskCats = catList => catList.filter(k => k.name !== 'Trace');
export const catColor = (catList, id) => CAT_COLORS[catList.find(c => c.id === id)?.name] || '#6b7280';
export const repeatText = t => t.recurrence === 'weekly' ? (t.weekdays || []).map(d => DAYS[d - 1]).join(', ') : REPEATS[t.recurrence];
export const byDue = (a, b) => (a.status !== 'open') - (b.status !== 'open') || new Date(a.due_at || 0) - new Date(b.due_at || 0);
