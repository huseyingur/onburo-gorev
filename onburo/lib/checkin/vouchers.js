/* Acenta voucher metninden oda / tarih / misafir ayıklar. Tanınan şablonlar: Cyprus Royal, MTS Tur (ETS), TourPlus, Peninsula, CB Travel.
   Girdi, PDF'ten satır satır çıkarılmış düz metindir (bkz. read.js). Python referansıyla birebir aynı kurallar. */
import { key, num } from './text.js';
import { parseComp } from './comp.js';

const OCC = new Set(['SINGLE', 'DOUBLE', 'TWIN', 'TRIPLE', 'QUAD', 'QUADRUPLE']);
const TITLE = /^(Mrs|Mr|Ms|Miss|Chd|Child|Mstr|Inf|Infant)\.?\s+(.+)$/i;

function find(re, text) { const m = re.exec(text); return m ? m[1].trim() : null; }
function isoDate(s, order) { // order: 'dmy'; ayraç herhangi biri
  const m = s && /^(\d{2})\D(\d{2})\D(\d{4})$/.exec(s);
  if (!m) return null;
  const [d, mo, y] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const t = new Date(Date.UTC(y, mo - 1, d));
  return t.getUTCFullYear() === y && t.getUTCMonth() === mo - 1 && t.getUTCDate() === d ? `${y}-${String(mo).padStart(2, '0')}-${String(d).padStart(2, '0')}` : null;
}
const toInt = s => (s ? Number(s) : null);

// Ayar tablosunda olmayan pansiyon ifadeleri (sıra önemli)
const BOARD_PHRASES = [['HALFBOARDPLUS', 'HB+'], ['HALFBOARD', 'HB'], ['YARIMPANSIYON', 'HB'], ['BEDBREAKFAST', 'BB'], ['BEDANDBREAKFAST', 'BB'], ['ODAKAHVALTI', 'BB'], ['ROOMONLY', 'RO'], ['SADECEODA', 'RO']].map(([voucher_key, pms_code]) => ({ voucher_key, pms_code }));

export function detectConcept(text, concepts) {
  const k = key(text);
  const hit = [...concepts, ...BOARD_PHRASES].find(c => k.includes(key(c.voucher_key)));
  return hit ? hit.pms_code : null;
}

const newRoom = (text, concepts) => ({
  oda: null, giris: null, cikis: null, gece: null, toplam: null, para: null,
  konsept: detectConcept(text, concepts), guests: { ADT: [], CHD: [], INF: [] }
});

/* Dönen değer: { template, keys: [aday voucher no'lar], rooms: [...] } ya da tanınmazsa null */
export function parseVoucher(text, concepts = []) {
  const kt = key(text);
  const comp = parseComp(text);
  if (comp) return comp; // taranmış Comp / House Use formu

  if (kt.includes('OTELVOUCHER')) { // Cyprus Royal Tourism
    const rm = newRoom(text, concepts);
    const keys = [find(/Voucher No:\s*(\S+)/, text)];
    rm.oda = find(/^Oda Tipi\s+(.+)$/m, text);
    rm.giris = isoDate(find(/Giriş Tarihi\s+(\d{2}-\d{2}-\d{4})/, text));
    rm.cikis = isoDate(find(/Çıkış Tarihi\s+(\d{2}-\d{2}-\d{4})/, text));
    rm.gece = toInt(find(/Gece Sayısı\s+(\d+)/, text));
    for (const m of text.matchAll(/^(ADT|CHD|INF)\s*\([^)]*\)\s+(.+?)\s+\d{2}\/\d{2}\/\d{4}\s*$/gm)) rm.guests[m[1]].push(m[2]);
    const t = /TOPLAM:\s*([\d.,]+)\s*([A-Z]{3})/.exec(text);
    if (t) { rm.toplam = num(t[1]); rm.para = t[2]; }
    return { template: 'Cyprus Royal Tourism', keys, rooms: [rm] };
  }

  if (kt.includes('REZERVASYONFORMU') && kt.includes('REFNO')) { // MTS Tur (ETS): PMS'teki numara Ref.No
    const rm = newRoom(text, concepts);
    const keys = [find(/Ref\.No\s*:\s*(\d+)/, text), find(/Voucher No\s*:\s*(\d+)/, text)];
    rm.oda = find(/^\s*\d+\s+(.+?\d\+\d)\s+\d+\s*\+\s*\d+\s*\+\s*\d+/m, text);
    rm.oda = rm.oda || find(/^\s*(?:Oda\s*:\s*)?\d+\s+(?:(?:SNG|DBL|TWN|TWIN|TRP|TPL|QDR|QUAD)\s+)?(.+?)\s+\d+\s*\+\s*\d+\s*\+\s*\d+/m, text);
    rm.cikis = isoDate(find(/Çıkış Tarihi\s*:\s*(\d{2}\.\d{2}\.\d{4})/, text));
    // Giriş değeri bazen bir alt satıra kayar (araya isim satırı girer)
    rm.giris = isoDate(find(/Giriş Tarihi\s*:\s*(?:[^\n\d]*\n)?\s*(\d{2}\.\d{2}\.\d{4})/, text));
    rm.gece = toInt(find(/Toplam Geceleme\s*:\s*(\d+)/, text));
    for (const m of text.matchAll(/^(?:\s*\d+\s*\)\s*)?\s*\d+\.\s+(ADL|CHD|INF)\s+(.+?)\s+\d+,\d/gm)) rm.guests[m[1] === 'ADL' ? 'ADT' : m[1]].push(m[2]);
    return { template: 'MTS Tur', keys, rooms: [rm] };
  }

  if (kt.includes('FOLYOTOPLAMI') && kt.includes('REZERVASYONNUMARASI')) { // otelin kendi vouchera: Booking.com vb.
    const rm = newRoom(text, concepts);
    const no = find(/Rezervasyon numarası\s*:\s*(\S+)/, text);
    const keys = no ? [no.split('.')[0], no, no.split('.')[1]].filter(Boolean) : [null];
    const MO = { OCA: 1, SUB: 2, MAR: 3, NIS: 4, MAY: 5, HAZ: 6, TEM: 7, AGU: 8, EYL: 9, EKI: 10, KAS: 11, ARA: 12 };
    const dt = lbl => { const m = new RegExp(`${lbl}\\s*:\\s*(\\d{1,2})\\s+(\\S{3})\\S*\\s+(\\d{4})`).exec(text); const mo = m && MO[key(m[2])]; return mo ? isoDate(`${m[1].padStart(2, '0')}.${String(mo).padStart(2, '0')}.${m[3]}`) : null; };
    rm.giris = dt('Giriş Tarihi'); rm.cikis = dt('Çıkış Tarihi');
    const days = [...text.matchAll(/^(\d{2}\/\d{2}\/\d{4})\s+.+?\s+(\d+)\s+(\d+)\s+[\d.,]+\s*\S$/gm)];
    rm.gece = days.length || null;
    rm.oda = find(/^İsim\s:\s*(.+?)\s+-\s+/m, text);
    for (const m of text.matchAll(/^Ad\s*:\s*(.+?)\s+Soyad\s*:\s*(.+)$/gm)) rm.guests.ADT.push(`${m[1]} ${m[2]}`);
    if (!rm.guests.ADT.length) { const n = find(/^Misafir\s*:\s*(.+)$/m, text); if (n) rm.guests.ADT.push(n); }
    if (days[0]) { // isimde yalnız ana misafir varsa kalan kişiler yer tutucu sayılır
      while (rm.guests.ADT.length < Number(days[0][2])) rm.guests.ADT.push('NO NAME');
      while (rm.guests.CHD.length < Number(days[0][3])) rm.guests.CHD.push('NO NAME');
    }
    const t = /Genel Toplam\s*:\s*([\d.,]+)\s*(€|EUR|\$|USD|£|GBP|TL)/.exec(text);
    if (t) { rm.toplam = num(t[1]); rm.para = { '€': 'EUR', '$': 'USD', '£': 'GBP' }[t[2]] || t[2]; }
    return { template: find(/^Acente\s*:\s*(.+)$/m, text) || 'Booking.com', keys, rooms: [rm] };
  }

  if (kt.includes('HOTELRESERVATIONFORM') || kt.includes('OTELREZERVASYONFISI')) { // TourPlus, Peninsula, CB Travel
    const template = kt.includes('HOTELRESERVATIONFORM') ? 'TourPlus' : kt.includes('DEBASETOUR') ? 'DE-BASE Tour' : 'Peninsula / CB Travel';
    const vno = find(/Voucher N[or]\s*:\s*([A-Za-z0-9][A-Za-z0-9-]*)/, text); // C2IJM-DEBASE gibi harfli numaralar
    const keys = [...new Set([vno, vno && vno.split('-')[0]].filter(Boolean))];
    const rooms = [];
    for (const ch of text.split(/^(?=Toplam Pax\s*:)/m)) { // bir voucherda birden fazla oda olabilir
      const rm = newRoom(ch, concepts), body = [];
      for (let l of ch.split(/\r?\n/)) {
        l = l.trim();
        const m = TITLE.exec(l);
        if (m) { // misafir satırı: tarih hesabına girmez (doğum tarihleri karışmasın)
          const t = m[1].toLowerCase();
          const typ = t.startsWith('inf') ? 'INF' : ['chd', 'child', 'mstr'].includes(t) ? 'CHD' : 'ADT';
          rm.guests[typ].push(m[2].split(/\s+/).filter(x => x && !/\d/.test(x) && x !== 'Y' && !/^X+$/i.test(x)).join(' '));
        } else if (!/^(Tarih|Date)\s*:|Selling Date|Satış Tarihi/.test(l)) body.push(l);
      }
      if (!Object.values(rm.guests).some(g => g.length)) continue;
      const b = body.join('\n');
      // \b değil (?<!\d)/(?!\d) kullanılır: PDF'ten çıkan metinde tarih bir sonraki kelimeye boşluksuz
      // bitişebiliyor (ör. "25/12/2026Room") ve rakam-harf geçişi \b için sınır sayılmadığından tarih kaçırılıyordu.
      const ds = [...new Set([...b.matchAll(/(?<!\d)\d{2}\/\d{2}\/\d{4}(?!\d)/g)].map(x => isoDate(x[0])).filter(Boolean))].sort();
      if (ds.length >= 2) { rm.giris = ds[0]; rm.cikis = ds[ds.length - 1]; }
      rm.oda = (find(/Oda Tipi\s*:\s*[A-Z0-9]+\s*\((.+\))\*{0,3}\)\s*$/m, b)?.replace(/\*+$/, '').trim() || ([...b.matchAll(/\(([^)]+)\)/g)].map(x => x[1].trim())
        .find(p => /[A-Za-z]/.test(p) && !OCC.has(key(p)) && !p.toUpperCase().includes('INCLUSIVE')))) ?? null;
      rooms.push(rm);
    }
    return rooms.length ? { template, keys, rooms } : null;
  }
  return null;
}
