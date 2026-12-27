// İndirilen plan dosyası, yükleme okuyucusuyla aynı veriyi geri vermeli
import test from 'node:test';
import assert from 'node:assert/strict';
import { planXlsx } from '../lib/planexport.js';
import { readWorkbook, parseWorkbook } from '../lib/shiftplan.js';

const type = (code, sort, a, b) => ({ code, sort, start_time: a, start_offset: 0, end_time: b, end_offset: 0 });

test('indirilen plan geri okunur', async () => {
  const staff = [
    { id: 1, full_name: 'Ayşe Öz', title: 'Resepsiyonist', department: 'Resepsiyon', sort_order: 1, active: true },
    { id: 2, full_name: 'Ali <Can> & Oğlu', title: '', department: 'Rezidans', sort_order: 2, active: true },
    { id: 3, full_name: 'Planı Yok', title: 'Bellboy', department: 'Rezidans', sort_order: 3, active: true },
    { id: 4, full_name: 'Ayrılan', title: 'Bellboy', department: 'Rezidans', sort_order: 4, active: false }
  ];
  const day = (staff_id, plan_date, x) => ({ staff_id, plan_date, start_code: null, end_code: null, absence_code: null, block: null, uncertain: false, ...x });
  const rows = [
    day(1, '2026-12-28', { start_code: 'A', end_code: 'B' }),
    day(1, '2026-12-29', { absence_code: 'Y.I' }),
    day(2, '2027-01-03', { start_code: 'B', end_code: 'B', block: 'C', uncertain: true })
  ];
  const buf = planXlsx({ weekStart: '2026-12-28', staff, rows, types: { A: type('A', 1, '08:00', '16:00') }, stats: { '2026-12-28': { checkin: 12, checkout: 0, occupied_rooms: 90 } }, notes: 'Not 1\nNot 2' });
  const [p] = parseWorkbook(await readWorkbook(buf.buffer));

  assert.equal(p.weekStart, '2026-12-28');
  assert.deepEqual(p.staff.map(s => [s.name, s.title, s.dept]), [['Ayşe Öz', 'Resepsiyonist', 'Resepsiyon'], ['Ali <Can> & Oğlu', '-', 'Rezidans'], ['Planı Yok', 'Bellboy', 'Rezidans']]);
  assert.deepEqual([p.staff[0].days[0].start, p.staff[0].days[0].end, p.staff[0].days[1].code], ['A', 'B', 'Y.I']);
  assert.deepEqual([p.staff[1].days[6].start, p.staff[1].days[6].block, p.staff[1].days[6].uncertain], ['B', 'C', true]);
  assert.deepEqual([p.stats.checkin[0], p.stats.checkout[0], p.stats.occ[0], p.stats.checkin[1]], [12, 0, 90, null]);
  assert.deepEqual(p.legend, [{ code: 'A', range: '08:00-16:00' }]);
  assert.deepEqual(p.notes, ['Not 1', 'Not 2']);
});
