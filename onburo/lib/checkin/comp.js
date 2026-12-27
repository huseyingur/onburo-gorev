/* Comp / House Use formu (taranmış, OCR metni). Organization = PMS'teki voucher no. Grup formunda oda tipi önemsiz, oda sayısı yeterli. */
import { key } from './text.js';

const val = (re, t) => { const m = re.exec(t); return m ? m[1].trim() : null; };
const pad = n => String(n).padStart(2, '0');
function dmy(s) { // 26.12.2026 / 10.1.2027
  const m = s && /(\d{1,2})\D+(\d{1,2})\D+(\d{4})/.exec(s);
  if (!m) return null;
  const [d, mo, y] = [+m[1], +m[2], +m[3]], t = new Date(Date.UTC(y, mo - 1, d));
  return t.getUTCFullYear() === y && t.getUTCMonth() === mo - 1 && t.getUTCDate() === d ? `${y}-${pad(mo)}-${pad(d)}` : null;
}
function digits(s) { // OCR "Z" -> 2 gibi karışıklıkları düzeltir
  const t = String(s || '').trim().split(/\s+/)[0] || '';
  const f = /^\d+$/.test(t) ? t : t.replace(/[Zz]/g, '2').replace(/[Oo]/g, '0').replace(/[Il|]/g, '1').replace(/S/g, '5');
  return /^\d+$/.test(f) ? Number(f) : null;
}

export function parseComp(text) {
  const kt = key(text);
  if (!(kt.includes('HOUSEUSE') || (kt.includes('RESERVATIONDETAILS') && kt.includes('ARRIVALDATE')))) return null;
  const line = lbl => val(new RegExp(`^\\s*${lbl}\\s+(.+)$`, 'im'), text);
  const name = line('Name\\W*(?:&\\W*)?Surname') || '';
  const room = line('Room\\s*Type') || '';
  const org = line('Organi[sz]ation');
  const n = [...room.matchAll(/(\d+)\s*[O0]DA/gi)].reduce((s, m) => s + Number(m[1]), 0); // "1 ODA JSUITE - 2 ODA RS 1+1"
  const giris = dmy(line('Arrival\\s*Date')), cikis = dmy(line('Departure\\s*Date'));
  const pax = digits(line('Pax'));
  const rm = {
    oda: n ? null : room || null, giris, cikis, konsept: null, toplam: null, para: null, pax,
    gece: giris && cikis ? Math.round((Date.parse(cikis) - Date.parse(giris)) / 864e5) : null,
    guests: { ADT: name.split(/\s*(?:&|\/|\bVE\b|\bAND\b)\s*/i).map(x => x.trim()).filter(Boolean), CHD: [], INF: [] }
  };
  return { template: 'Comp Formu', keys: org ? [org] : [], comp: { org: org || '', rooms: n || 1, pax }, ocr: /^\[\[OCR\]\]/.test(text), rooms: [rm] };
}
