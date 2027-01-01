/* Tekrarlayan şablondan o günün görevi: cron, yeni kayıt ve "devam ettir" aynı alanları üretir */
import { dueFor } from './util.js';

export const taskFromTemplate = (t, date) => ({
  title: t.title, description: t.description, category_id: t.category_id, shift: t.shift, assignee: t.assignee,
  allowed_groups: t.allowed_groups || null, kind: t.kind || 'normal', audience: t.audience || null, link: t.link || null,
  due_date: date, due_at: dueFor(t, date), template_id: t.id
});
