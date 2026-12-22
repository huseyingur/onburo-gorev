/* Eksik bilgi kontrolü (saf): PMS "Misafir Rezervasyonları" satırlarından eksik kimlik / telefon tespiti ve güncel rapor doğrulaması.
   Kimlik ve telefon değerleri okunmaz; yalnızca dolu / boş bilgisi kullanılır. */
import { key as nameKey } from '../checkin/text.js';

/* Boş: yok, yalnız boşluk ya da "-" */
export const isBlank = v => { const s = v === null || v === undefined ? '' : String(v).trim(); return s === '' || s === '-'; };

const market = v => String(v ?? '').trim().toUpperCase();

/* Satır başına kararlı anahtar: rezervasyon (yoksa oda) + isim; aynı anahtar tekrarlanırsa #2, #3 eklenir */
export function keyRows(rows) {
  const seen = new Map();
  return rows.map(row => {
    const base = `${row.rez_id || row.room_no}|${nameKey(row.guests)}`;
    const n = (seen.get(base) || 0) + 1;
    seen.set(base, n);
    return { key: n === 1 ? base : `${base}#${n}`, row };
  });
}

/* Sütun yoksa "herkes eksik" / "kimse eksik" denmez: açık hata verilir. Kimlik için hem TC hem Pasaport sütunu gerekir. */
function assertColumns(rows, excludedMarkets = []) {
  if (!rows.length) return;
  if (rows.every(r => r.tc === undefined) || rows.every(r => r.passport === undefined)) throw new Error('Listede TC Kimlik / Pasaport sütunu yok.');
  if (rows.every(r => r.phone === undefined)) throw new Error('Listede Kontak Telefonu sütunu yok.');
  if (excludedMarkets.length && rows.every(r => r.market === undefined)) throw new Error('Listede Market sütunu yok; elenecek marketler uygulanamaz.');
}

const lacks = (row, f) => (f === 'kimlik' ? isBlank(row.tc) && isBlank(row.passport) : isBlank(row.phone));

/* Elenen marketler (excludedMarkets) atlanır; geri kalanlarda eksik kimlik / telefon listelenir */
export function findMissing(rows, excludedMarkets = []) {
  assertColumns(rows, excludedMarkets);
  const skip = new Set(excludedMarkets.map(market));
  const items = []; const checked = {}; const excluded = {};
  for (const { key, row } of keyRows(rows)) {
    const m = market(row.market);
    if (skip.has(m)) { excluded[m] = (excluded[m] || 0) + 1; continue; }
    checked[m] = (checked[m] || 0) + 1;
    const eksik = ['kimlik', 'telefon'].filter(f => lacks(row, f));
    if (eksik.length) items.push({ key, room_no: row.room_no, guest: row.guests, agency: row.agency || '', market: m, rez_id: row.rez_id || '', arrival: row.arrival || null, eksik });
  }
  return { items, checked, excluded };
}

/* Tamamlandı işaretlenenleri güncel raporda kontrol eder: dolu | hala_eksik | bulunamadi */
export function verifyCompleted(items, entries, freshRows) {
  assertColumns(freshRows);
  const fresh = new Map(keyRows(freshRows).map(x => [x.key, x.row]));
  const out = [];
  for (const e of entries) {
    if (!e.tamamlandi) continue;
    const item = items.find(i => i.key === e.satir_key);
    if (!item) continue;
    const row = fresh.get(item.key);
    if (!row) { out.push({ key: item.key, sonuc: 'bulunamadi', eksik: [] }); continue; }
    const still = item.eksik.filter(f => lacks(row, f));
    out.push({ key: item.key, sonuc: still.length ? 'hala_eksik' : 'dolu', eksik: still });
  }
  return out;
}
