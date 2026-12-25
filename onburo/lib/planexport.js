/* Haftalık planı .xlsx olarak yazar (ek bağımlılık yok). Saf fonksiyonlar.
   Düzen, yükleme okuyucusunun (shiftplan.js parsePlan) beklediği düzendir: indirilen dosya düzenlenip geri yüklenebilir. */
import { zipStore } from './wiki/zip.js';
import { addIso, rangeText } from './shiftplan.js';

const DAYS = ['PAZARTESİ', 'SALI', 'ÇARŞAMBA', 'PERŞEMBE', 'CUMA', 'CUMARTESİ', 'PAZAR'];
// styles.xml içindeki cellXfs sırası
const BORDER = 1, HEAD = 2, DATE = 3, BOLD = 4;

const esc = s => String(s).replace(/[\x00-\x08\x0B\x0C\x0E-\x1F]/g, '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const col = n => String.fromCharCode(64 + n); // en fazla 16. sütun (P)
const serial = iso => (Date.parse(iso + 'T00:00:00Z') - Date.UTC(1899, 11, 30)) / 86400000;

const cellText = r => {
  if (!r) return '';
  let s = r.absence_code || (r.end_code && r.end_code !== r.start_code ? `${r.start_code} + ${r.end_code}` : r.start_code);
  if (r.block) s += ` ( ${r.block} BLOK )`;
  return r.uncertain ? `${s} ?` : s;
};

/* { weekStart, staff[], rows[] (staff_plan), types{}, stats{tarih: {checkin, checkout, occupied_rooms}}, notes } -> Uint8Array */
export function planXlsx({ weekStart, staff, rows, types = {}, stats = {}, notes = '' }) {
  const dates = Array.from({ length: 7 }, (_, i) => addIso(weekStart, i));
  const grid = new Map(); // satır -> Map(sütun -> [değer, stil])
  const put = (r, c, v, style = 0) => { if (!grid.has(r)) grid.set(r, new Map()); grid.get(r).set(c, [v ?? '', style]); };

  put(1, 2, 'AD SOYAD', HEAD); put(1, 3, 'GÖREV', HEAD);
  put(2, 2, '', HEAD); put(2, 3, '', HEAD);
  dates.forEach((d, i) => { put(1, 4 + i, DAYS[i], HEAD); put(2, 4 + i, serial(d), DATE); });

  let r = 3;
  for (const [key, label] of [['checkin', 'C/IN'], ['checkout', 'C/OUT'], ['occupied_rooms', 'OCC. ROOM']]) {
    put(r, 3, label, BOLD);
    dates.forEach((d, i) => put(r, 4 + i, stats[d]?.[key] ?? '', BORDER));
    r++;
  }

  const byDay = new Map(rows.map(x => [`${x.staff_id}:${x.plan_date}`, x]));
  const inWeek = new Set(rows.filter(x => dates.includes(x.plan_date)).map(x => x.staff_id));
  const groups = new Map([['', []]]); // bölümsüzler başta: başlıksız satır bir önceki bölüme yazılmış sayılır
  for (const s of staff.filter(x => x.active || inWeek.has(x.id)).sort((a, b) => a.sort_order - b.sort_order)) {
    const k = s.department || '';
    if (!groups.has(k)) groups.set(k, []);
    groups.get(k).push(s);
  }
  for (const [dept, list] of groups) {
    if (!list.length) continue;
    if (dept) put(r++, 2, dept, BOLD); // ünvan sütunu boş = bölüm başlığı
    for (const s of list) {
      put(r, 2, s.full_name, BORDER); put(r, 3, s.title || '-', BORDER); // ünvan boş kalırsa satır bölüm başlığı sanılır
      dates.forEach((d, i) => put(r, 4 + i, cellText(byDay.get(`${s.id}:${d}`)), BORDER));
      r++;
    }
  }

  // Sağdaki vardiya saatleri (M, N) ve notlar (P)
  Object.values(types).sort((a, b) => a.sort - b.sort).forEach((t, i) => { put(3 + i, 13, t.code, BORDER); put(3 + i, 14, rangeText(t, t), BORDER); });
  notes.split('\n').filter(x => x.trim()).forEach((line, i) => put(3 + i, 16, line.trim()));

  const sheetData = [...grid].sort((a, b) => a[0] - b[0]).map(([n, cells]) => `<row r="${n}">${[...cells].sort((a, b) => a[0] - b[0]).map(([c, [v, s]]) =>
    typeof v === 'number' ? `<c r="${col(c)}${n}" s="${s}"><v>${v}</v></c>`
      : v === '' ? `<c r="${col(c)}${n}" s="${s}"/>`
        : `<c r="${col(c)}${n}" s="${s}" t="inlineStr"><is><t xml:space="preserve">${esc(v)}</t></is></c>`).join('')}</row>`).join('');

  const width = (min, max, w) => `<col min="${min}" max="${max}" width="${w}" customWidth="1"/>`;
  const sheetName = `${weekStart.slice(8)}.${weekStart.slice(5, 7)}.${weekStart.slice(0, 4)}`;
  const NS = 'http://schemas.openxmlformats.org';
  const ML = `${NS}/spreadsheetml/2006/main`;
  const side = n => `<${n} style="thin"/>`;
  const xf = (font, fill, border, fmt = 0) => `<xf numFmtId="${fmt}" fontId="${font}" fillId="${fill}" borderId="${border}" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"/>`;
  const files = {
    '[Content_Types].xml': `<Types xmlns="${NS}/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>`,
    '_rels/.rels': `<Relationships xmlns="${NS}/package/2006/relationships"><Relationship Id="rId1" Type="${NS}/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>`,
    'xl/workbook.xml': `<workbook xmlns="${ML}" xmlns:r="${NS}/officeDocument/2006/relationships"><sheets><sheet name="${sheetName}" sheetId="1" r:id="rId1"/></sheets></workbook>`,
    'xl/_rels/workbook.xml.rels': `<Relationships xmlns="${NS}/package/2006/relationships"><Relationship Id="rId1" Type="${NS}/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="${NS}/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>`,
    'xl/styles.xml': `<styleSheet xmlns="${ML}"><numFmts count="1"><numFmt numFmtId="164" formatCode="dd\\.mm\\.yyyy"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFD9E1F2"/></patternFill></fill></fills><borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border><border>${['left', 'right', 'top', 'bottom'].map(side).join('')}<diagonal/></border></borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="5">${xf(0, 0, 0)}${xf(0, 0, 1)}${xf(1, 2, 1)}${xf(1, 2, 1, 164)}${xf(1, 0, 0)}</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>`,
    'xl/worksheets/sheet1.xml': `<worksheet xmlns="${ML}"><sheetViews><sheetView workbookViewId="0"><pane xSplit="3" ySplit="2" topLeftCell="D3" state="frozen"/></sheetView></sheetViews><cols>${width(1, 1, 3)}${width(2, 2, 26)}${width(3, 3, 22)}${width(4, 10, 16)}${width(11, 13, 5)}${width(14, 14, 13)}${width(16, 16, 50)}</cols><sheetData>${sheetData}</sheetData><pageSetup orientation="landscape" paperSize="9"/></worksheet>`
  };
  const enc = new TextEncoder();
  return zipStore(Object.entries(files).map(([name, xml]) => ({ name, data: enc.encode('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n' + xml) })));
}
