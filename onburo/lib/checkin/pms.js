/* PMS (Elektraweb) Excel raporu okuyucu. Sütunlar adına göre okunur (sıraya göre değil); tüm sayfalar ve ilk 60 satır taranır. */
import { key } from './text.js';
const addIso = (s, n) => { const d = new Date(s + 'T00:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };

const text = v => (v === null || v === undefined ? '' : String(v).replace(/\s+/g, ' ').trim());
const int = v => Math.trunc(Number(v) || 0);

function isoDate(v) {
  if (typeof v === 'number') return addIso('1899-12-30', Math.floor(v));
  const s = text(v);
  let m = /^(\d{4})-(\d{2})-(\d{2})/.exec(s);
  if (m) return `${m[1]}-${m[2]}-${m[3]}`;
  m = /^(\d{1,2})[./](\d{1,2})[./](\d{4})/.exec(s);
  return m ? `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}` : null;
}

/* Sütun adları: ilk ad PMS'in standart başlığıdır; diğerleri yaygın alternatiflerdir. Eşleştirme harf büyüklüğü, Türkçe karakter,
   boşluk ve noktalamadan bağımsızdır ("Geliş", "GELIS", "Geliş Tarihi" aynı sayılır). */
const COLS = {
  room: ['Oda No', 'Oda', 'Oda Numarası', 'Oda Numarasi', 'Room', 'Room No'],
  agency: ['Acenta / Firma', 'Acenta', 'Firma', 'Agency'],
  guests: ['Misafirler', 'Misafir', 'Misafir Adı', 'Misafir Adı Soyadı', 'Misafir Ad Soyad', 'Konuk', 'Konuklar', 'Ad Soyad', 'Adı Soyadı', 'Guests', 'Guest', 'Guest Name'],
  arrival: ['Geliş', 'Giriş', 'Geliş Tarihi', 'Giriş Tarihi', 'Arrival', 'Check In'],
  departure: ['Ayrılış', 'Çıkış', 'Ayrılış Tarihi', 'Çıkış Tarihi', 'Departure', 'Check Out'],
  roomType: ['Oda Tipi', 'Room Type'],
  board: ['Pan Tipi', 'Pansiyon', 'Pan', 'Board'],
  nights: ['Gece', 'Geceleme', 'Nights'],
  adults: ['Yetişkin', 'Yetiskin', 'Adult', 'Adults'],
  chd1: ['Çck1', 'Cck1', 'Çocuk1'], chd2: ['Çck2', 'Cck2', 'Çocuk2'], infants: ['Bebek', 'Infant'],
  price: ['Fiyat', 'Price'], currency: ['Döviz', 'Para Birimi', 'Currency'], total: ['Toplam Fiyat', 'Toplam', 'Total'],
  phone: ['Kontak Telefonu', 'Kontak Tel', 'Telefon', 'Phone'],
  voucher: ['Voucher No', 'Voucher', 'Voucher Numarası'],
  market: ['Market', 'Pazar'],
  tc: ['TC Kimlik No', 'TC Kimlik', 'TCKN'],
  passport: ['Pasaport No', 'Pasaport'],
  rezId: ['Rez Id', 'Rez No', 'Rezervasyon No']
};
const LABEL = { room: 'Oda No', guests: 'Misafirler', arrival: 'Geliş', departure: 'Ayrılış' };
const lookup = new Map(Object.entries(COLS).flatMap(([f, names]) => names.map(n => [key(n), f])));

/* sheets: readWorkbook() çıktısı. Tüm sayfalarda, ilk 60 satırda başlık satırı aranır.
   options.required: bulunması zorunlu alanlar (voucher kontrolü tarihleri de ister; kayıt belgesi kontrolü yalnızca oda ve misafir ister). */
export function parsePms(sheets, { required = ['room', 'guests', 'arrival', 'departure'] } = {}) {
  if (!sheets.length) throw new Error('Excel dosyasında sayfa bulunamadı.');
  let seen = [];
  for (const sheet of sheets) {
    const byRow = new Map(); // satır -> { alan: sütun }, ham başlık metinleri
    const texts = new Map();
    for (const [k, v] of sheet.cells) {
      const [r, c] = k.split(':').map(Number);
      if (r > 60) continue;
      const f = lookup.get(key(v));
      if (f) byRow.set(r, { ...(byRow.get(r) || {}), [f]: byRow.get(r)?.[f] ?? c });
      if (typeof v === 'string') texts.set(r, [...(texts.get(r) || []), v.trim()]);
    }
    const hit = [...byRow].sort((a, b) => a[0] - b[0]).find(([, col]) => required.every(f => col[f]));
    if (!hit) { const longest = [...texts.values()].sort((a, b) => b.length - a.length)[0]; if (longest && longest.length > seen.length) seen = longest; continue; }
    const [hr, col] = hit;
    const last = Math.max(...[...sheet.cells.keys()].map(k => Number(k.split(':')[0])));
    const g = (r, f) => (col[f] ? sheet.cells.get(`${r}:${col[f]}`) : undefined);
    const rows = [];
    for (let r = hr + 1; r <= last; r++) {
      if (!text(g(r, 'room')) || !text(g(r, 'guests'))) continue; // rapor sonundaki toplam satırları
      rows.push({
        line: r, room_no: text(g(r, 'room')), agency: text(g(r, 'agency')), guests: text(g(r, 'guests')),
        arrival: isoDate(g(r, 'arrival')), departure: isoDate(g(r, 'departure')),
        room_type: text(g(r, 'roomType')), board: text(g(r, 'board')),
        nights: int(g(r, 'nights')), adults: int(g(r, 'adults')), chd1: int(g(r, 'chd1')), chd2: int(g(r, 'chd2')), infants: int(g(r, 'infants')),
        price: Number(g(r, 'price')) || 0, currency: text(g(r, 'currency')), total: Number(g(r, 'total')) || 0,
        phone: col.phone ? text(g(r, 'phone')) : undefined, // undefined = listede telefon sütunu yok
        voucher: text(g(r, 'voucher')).replace(/\.0$/, ''),
        market: col.market ? text(g(r, 'market')) : undefined, // undefined = listede Market sütunu yok
        tc: col.tc ? text(g(r, 'tc')) : undefined, passport: col.passport ? text(g(r, 'passport')) : undefined, // undefined = listede sütun yok
        rez_id: text(g(r, 'rezId')).replace(/\.0$/, '')
      });
    }
    if (rows.length) return { rows };
  }
  const found = seen.length ? ` Dosyada görülen başlıklar: ${seen.slice(0, 25).join(' | ')}.` : '';
  throw new Error(`Başlık satırı bulunamadı. Gerekli sütunlar: ${required.map(f => LABEL[f]).join(', ')}.${found}`);
}
