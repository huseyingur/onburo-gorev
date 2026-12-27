/* Haftalık planı .xlsx olarak yazar (ek bağımlılık yok). Saf fonksiyonlar.
   Düzen, yükleme okuyucusunun (shiftplan.js parsePlan) beklediği düzendir: indirilen dosya düzenlenip geri yüklenebilir.
   Hücreler vardiyaya göre renklendirilir, izin/off günleri ayrı renkte, rezidans BLOK ataması turuncu kenarlıkla vurgulanır. */
import { zipStore } from './wiki/zip.js';
import { addIso, rangeText } from './shiftplan.js';

const DAYS = ['PAZARTESİ', 'SALI', 'ÇARŞAMBA', 'PERŞEMBE', 'CUMA', 'CUMARTESİ', 'PAZAR'];
// Vardiya renk paleti: app'teki A/B/C vardiya renkleriyle uyumlu tonlar + ek tonlar (7+ vardiya tipi için)
const SHIFT_PALETTE = ['E2F4F6', 'FBE9F2', 'ECEBFB', 'FDF2D9', 'E6F4EA', 'E8EAF6', 'F3E8FF', 'FCE8D6'];
const HEAD_FILL = 'D9E1F2';
const OFF_FILL = 'EAECF0'; // izin / off günü
const BLOCK_BORDER_RGB = 'E08A1F'; // rezidans BLOK ataması: turuncu kenarlık

// styles.xml içindeki cellXfs sırası (sabit kısım; vardiya renkleri bunun ardına eklenir)
const BORDER = 1, HEAD = 2, DATE = 3, BOLD = 4, OFF = 5, OFF_BLOCK = 6, BLOCK_PLAIN = 7;
const SHIFT_BASE = 8; // ardından N adet vardiya stili, sonra N adet vardiya+BLOK stili gelir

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

  // Vardiya tipi -> renk sırası (sort sırasına göre; palet biterse döngüye girer)
  const typeList = Object.values(types).sort((a, b) => a.sort - b.sort);
  const shiftIndex = new Map(typeList.map((t, i) => [t.code, i]));
  const N = typeList.length;
  const shiftStyle = code => shiftIndex.has(code) ? SHIFT_BASE + shiftIndex.get(code) : undefined;
  const shiftBlockStyle = code => shiftIndex.has(code) ? SHIFT_BASE + N + shiftIndex.get(code) : BLOCK_PLAIN;
  const styleFor = r => {
    if (!r) return BORDER;
    if (r.absence_code) return r.block ? OFF_BLOCK : OFF;
    if (r.block) return shiftBlockStyle(r.start_code);
    return shiftStyle(r.start_code) ?? BORDER;
  };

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
      dates.forEach((d, i) => { const rec = byDay.get(`${s.id}:${d}`); put(r, 4 + i, cellText(rec), styleFor(rec)); });
      r++;
    }
  }

  // Sağdaki vardiya saatleri (M, N) — kod hücresi kendi vardiya rengiyle, bir bakışta renk-kod eşlemesi olsun diye
  typeList.forEach((t, i) => { put(3 + i, 13, t.code, SHIFT_BASE + i); put(3 + i, 14, rangeText(t, t), BORDER); });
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
  const sideColor = (n, rgb) => `<${n} style="thin"><color rgb="FF${rgb}"/></${n}>`;

  // --- stiller: sabit kısım + her vardiya tipi için bir dolgu (ve BLOK kenarlıklı ikinci bir kopyası) ---
  const fills = ['none', HEAD_FILL, OFF_FILL, ...typeList.map((_, i) => SHIFT_PALETTE[i % SHIFT_PALETTE.length])];
  // fillId: 0 -> none, 1 -> HEAD_FILL, 2 -> OFF_FILL, 3.. -> vardiya renkleri (fills dizisindeki konum = fillId)
  const fillXml = fills.map(f => f === 'none' ? '<fill><patternFill patternType="none"/></fill>' : `<fill><patternFill patternType="solid"><fgColor rgb="FF${f}"/></patternFill></fill>`).join('');
  const bordersXml = [
    '<border><left/><right/><top/><bottom/><diagonal/></border>', // 0: kenarlık yok
    `<border>${['left', 'right', 'top', 'bottom'].map(side).join('')}<diagonal/></border>`, // 1: ince siyah
    `<border>${['left', 'right', 'top', 'bottom'].map(n => sideColor(n, BLOCK_BORDER_RGB)).join('')}<diagonal/></border>`, // 2: BLOK turuncu
  ].join('');
  const xf = (font, fillId, borderId, fmt = 0) => `<xf numFmtId="${fmt}" fontId="${font}" fillId="${fillId}" borderId="${borderId}" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1"/>`;
  const cellXfsList = [
    xf(0, 0, 0),       // 0 PLAIN
    xf(0, 0, 1),       // 1 BORDER
    xf(1, 1, 1),       // 2 HEAD
    xf(1, 1, 1, 164),  // 3 DATE
    xf(1, 0, 0),       // 4 BOLD
    xf(0, 2, 1),       // 5 OFF
    xf(0, 2, 2),       // 6 OFF_BLOCK
    xf(0, 0, 2),       // 7 BLOCK_PLAIN
    ...typeList.map((_, i) => xf(0, 3 + i, 1)),       // 8..8+N-1: vardiya
    ...typeList.map((_, i) => xf(0, 3 + i, 2)),       // 8+N..8+2N-1: vardiya + BLOK
  ];

  const files = {
    '[Content_Types].xml': `<Types xmlns="${NS}/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>`,
    '_rels/.rels': `<Relationships xmlns="${NS}/package/2006/relationships"><Relationship Id="rId1" Type="${NS}/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>`,
    'xl/workbook.xml': `<workbook xmlns="${ML}" xmlns:r="${NS}/officeDocument/2006/relationships"><sheets><sheet name="${sheetName}" sheetId="1" r:id="rId1"/></sheets></workbook>`,
    'xl/_rels/workbook.xml.rels': `<Relationships xmlns="${NS}/package/2006/relationships"><Relationship Id="rId1" Type="${NS}/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="${NS}/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>`,
    'xl/styles.xml': `<styleSheet xmlns="${ML}"><numFmts count="1"><numFmt numFmtId="164" formatCode="dd\\.mm\\.yyyy"/></numFmts><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="${fills.length}">${fillXml}</fills><borders count="3">${bordersXml}</borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="${cellXfsList.length}">${cellXfsList.join('')}</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>`,
    'xl/worksheets/sheet1.xml': `<worksheet xmlns="${ML}"><sheetViews><sheetView workbookViewId="0"><pane xSplit="3" ySplit="2" topLeftCell="D3" state="frozen"/></sheetView></sheetViews><cols>${width(1, 1, 3)}${width(2, 2, 26)}${width(3, 3, 22)}${width(4, 10, 16)}${width(11, 13, 5)}${width(14, 14, 13)}${width(16, 16, 50)}</cols><sheetData>${sheetData}</sheetData><pageSetup orientation="landscape" paperSize="9"/></worksheet>`
  };
  const enc = new TextEncoder();
  return zipStore(Object.entries(files).map(([name, xml]) => ({ name, data: enc.encode('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n' + xml) })));
}
