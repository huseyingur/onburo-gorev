/* Rezervasyon listesi ve nöbetçi müdür Excel okuyucu. Saf fonksiyonlar. */
import { addIso, normName } from './shiftplan';
import { monday } from './util';
import { ratio } from './checkin/text';

const text = v => (v === null || v === undefined ? '' : String(v).replace(/\s+/g, ' ').trim());
const num = v => Math.max(0, Math.trunc(Number(v) || 0));

function isoDate(v) {
  if (typeof v === 'number') return addIso('1899-12-30', Math.floor(v));
  const s = text(v);
  let m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s);
  if (m) return `${m[1]}-${m[2]}-${m[3]}`;
  m = /^(\d{1,2})[./](\d{1,2})[./](\d{4})/.exec(s);
  return m ? `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}` : null;
}

/* Gerekli başlıkların tümünü içeren ilk satırı bulur: { sheet, row, col, last } */
function findTable(sheets, required) {
  for (const sheet of sheets) {
    const rows = new Map();
    let last = 0;
    for (const [k, v] of sheet.cells) {
      const [r, c] = k.split(':').map(Number);
      last = Math.max(last, r);
      if (r <= 15) rows.set(r, { ...rows.get(r), [normName(v)]: c });
    }
    for (const [row, col] of [...rows].sort((a, b) => a[0] - b[0]))
      if (required.every(h => col[normName(h)])) return { sheet, row, col, last };
  }
  throw new Error(`Başlık satırı bulunamadı. Gerekli sütunlar: ${required.join(', ')}.`);
}
const reader = t => (r, h) => t.sheet.cells.get(`${r}:${t.col[normName(h)]}`);

export function parseReservations(sheets) {
  const t = findTable(sheets, ['Acenta / Firma', 'Misafirler', 'Oda', 'Geliş', 'Ayrılış', 'Market']);
  const g = reader(t);
  const rows = [];
  let skipped = 0;
  for (let r = t.row + 1; r <= t.last; r++) {
    const arrival = isoDate(g(r, 'Geliş')), departure = isoDate(g(r, 'Ayrılış'));
    if (!arrival || !departure) { if (text(g(r, 'Misafirler'))) skipped++; continue; } // toplam satırları
    const project = text(g(r, 'Satış Projeleri'));
    rows.push({
      room_no: text(g(r, 'Oda No')), agency: text(g(r, 'Acenta / Firma')), voucher: text(g(r, 'Voucher')) || (project.includes('//') ? project : ''),
      guests: text(g(r, 'Misafirler')), vip: text(g(r, 'VIP')), rooms: num(g(r, 'Oda')), arrival, departure,
      adults: num(g(r, 'Yetişkin')), children: num(g(r, 'TÇck')), rate_type: text(g(r, 'K.Şekli')),
      market: text(g(r, 'Market')), special: text(g(r, 'Özel Durumlar')), rez_id: text(g(r, 'Rez Id'))
    });
  }
  if (!rows.length) throw new Error('Dosyada rezervasyon satırı bulunamadı.');
  // Haftalık listede en ileri giriş tarihi o haftanın içindedir
  const weekStart = monday(rows.reduce((m, x) => (x.arrival > m ? x.arrival : m), rows[0].arrival));
  return { weekStart, rows, skipped, rooms: rows.reduce((n, x) => n + x.rooms, 0) };
}

export function parseDuty(sheets) {
  const t = findTable(sheets, ['Tarih', 'Adı Soyadı']);
  const g = reader(t);
  const byDate = new Map();
  for (let r = t.row + 1; r <= t.last; r++) {
    const duty_date = isoDate(g(r, 'Tarih')), full_name = text(g(r, 'Adı Soyadı'));
    if (duty_date && full_name) byDate.set(duty_date, { duty_date, full_name, title: text(g(r, 'Görevi')), phone: text(g(r, 'telefon')) });
  }
  if (!byDate.size) throw new Error('Dosyada nöbet satırı bulunamadı.');
  return [...byDate.values()].sort((a, b) => a.duty_date.localeCompare(b.duty_date));
}

/* Excel'den okunan nöbet satırlarını Müdür Yönetimi roster'ı ile eşler. Excel'deki Görevi/Telefon
   göz ardı edilir: unvan ve telefon her zaman roster'daki kayıttan gelir (tek yerden yönetim).
   Tam eşleşme olmazsa en yakın 3 öneri (ratio() > 0.5) döner; admin ekranda seçer. */
export function matchDutyRoster(rows, roster) {
  const active = roster.filter(r => r.is_active);
  const byKey = new Map(active.map(r => [normName(r.full_name), r]));
  return rows.map(row => {
    const exact = byKey.get(normName(row.full_name));
    if (exact) return { duty_date: row.duty_date, full_name: row.full_name, manager_id: exact.id, suggestions: [] };
    const suggestions = active.map(r => ({ r, score: ratio(normName(row.full_name), normName(r.full_name)) }))
      .filter(x => x.score > 0.5).sort((a, b) => b.score - a.score).slice(0, 3).map(x => x.r);
    return { duty_date: row.duty_date, full_name: row.full_name, manager_id: null, suggestions };
  });
}
