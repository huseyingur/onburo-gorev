/* Haftalık planı .xlsx olarak yazar (ek bağımlılık yok). Saf fonksiyonlar.
   Düzen, yükleme okuyucusunun (shiftplan.js parsePlan) beklediği düzendir: indirilen dosya düzenlenip geri yüklenebilir.
   Renklendirme: izin/OFF her bölümde kırmızı. Rezidans bölümünde BLOK harfine göre (A/B/C), diğer bölümlerde Excel'in standart
   İyi/Nötr hücre stilleriyle (A=sarı-kahve, B=yeşil) ve C=mor. Bileşik vardiyada sıra A, B, C (A + D, D + B);
   diğer kodlar (tek başına D vb.) düz kalır. OFF günleri kalın, tüm hücreler ortalı. */
import { zipStore } from './wiki/zip.js';
import { addIso, rangeText } from './shiftplan.js';

const DAYS = ['PAZARTESİ', 'SALI', 'ÇARŞAMBA', 'PERŞEMBE', 'CUMA', 'CUMARTESİ', 'PAZAR'];
const HEAD_FILL = 'D9E1F2';

// styles.xml içindeki cellXfs sırası
const BORDER = 1, HEAD = 2, DATE = 3, BOLD = 4, OFF = 5, A_STYLE = 6, B_STYLE = 7;
const OFF_BOLD = 11, C_STYLE = 12;
const BLOK_STYLE = { A: 8, B: 9, C: 10 };

const esc = s => String(s).replace(/[\x00-\x08\x0B\x0C\x0E-\x1F]/g, '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const col = n => String.fromCharCode(64 + n); // en fazla 16. sütun (P)
const serial = iso => (Date.parse(iso + 'T00:00:00Z') - Date.UTC(1899, 11, 30)) / 86400000;
const isResidence = dept => /rezidans|residence/i.test(dept || '');

const cellText = r => {
  if (!r) return '';
  let s = r.absence_code || (r.end_code && r.end_code !== r.start_code ? `${r.start_code} + ${r.end_code}` : r.start_code);
  if (r.block) s += ` ( ${r.block} BLOK )`;
  return r.uncertain ? `${s} ?` : s;
};

// İzin/OFF kırmızı; Rezidans'ta BLOK harfine göre; diğer bölümlerde A/B/C içeren vardiyaya renk (öncelik bu sırada); gerisi düz
const styleFor = (r, residence) => {
  if (!r) return BORDER;
  if (r.absence_code) return r.absence_code === 'OFF' ? OFF_BOLD : OFF;
  if (residence) return (r.block && BLOK_STYLE[r.block]) || BORDER;
  const codes = [r.start_code, r.end_code];
  if (codes.includes('A')) return A_STYLE;
  if (codes.includes('B')) return B_STYLE;
  if (codes.includes('C')) return C_STYLE;
  return BORDER;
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
    const residence = isResidence(dept);
    if (dept) put(r++, 2, dept, BOLD); // ünvan sütunu boş = bölüm başlığı
    for (const s of list) {
      put(r, 2, s.full_name, BORDER); put(r, 3, s.title || '-', BORDER); // ünvan boş kalırsa satır bölüm başlığı sanılır
      dates.forEach((d, i) => { const rec = byDay.get(`${s.id}:${d}`); put(r, 4 + i, cellText(rec), styleFor(rec, residence)); });
      r++;
    }
  }

  // Sağdaki vardiya saatleri (M, N): A/B/C kodları kendi renkleriyle, diğerleri düz
  Object.values(types).sort((a, b) => a.sort - b.sort).forEach((t, i) => {
    put(3 + i, 13, t.code, t.code === 'A' ? A_STYLE : t.code === 'B' ? B_STYLE : t.code === 'C' ? C_STYLE : BORDER);
    put(3 + i, 14, rangeText(t, t), BORDER);
  });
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

  // fontId: 0 normal, 1 bold, 2 nötr(kahve) A, 3 iyi(yeşil) B, 4 kötü(kırmızı) OFF, 5 kalın kırmızı, 6 mor C
  const fontsXml = `<font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font><font><color rgb="FF9C6500"/><sz val="11"/><name val="Calibri"/></font><font><color rgb="FF006100"/><sz val="11"/><name val="Calibri"/></font><font><color rgb="FF9C0006"/><sz val="11"/><name val="Calibri"/></font><font><b/><color rgb="FF9C0006"/><sz val="11"/><name val="Calibri"/></font><font><color rgb="FF3F3A9E"/><sz val="11"/><name val="Calibri"/></font>`;
  // fillId: 0 yok, 1 başlık mavisi, 2 OFF(kırmızı), 3 A(sarı-kahve), 4 B(yeşil), 5 BLOK-A(mavi), 6 BLOK-B(sarı), 7 BLOK-C(turuncu), 8 C(mor)
  const fillHex = ['none', HEAD_FILL, 'FFC7CE', 'FFEB9C', 'C6EFCE', '00B0F0', 'FFFF00', 'FFC000', 'DDD9F7'];
  const fillsXml = fillHex.map(f => f === 'none' ? '<fill><patternFill patternType="none"/></fill>' : `<fill><patternFill patternType="solid"><fgColor rgb="FF${f}"/></patternFill></fill>`).join('');
  const bordersXml = ['<border><left/><right/><top/><bottom/><diagonal/></border>', `<border>${['left', 'right', 'top', 'bottom'].map(side).join('')}<diagonal/></border>`].join('');
  const xf = (font, fillId, borderId, fmt = 0) => `<xf numFmtId="${fmt}" fontId="${font}" fillId="${fillId}" borderId="${borderId}" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyBorder="1" applyAlignment="1"><alignment horizontal="center" vertical="center"/></xf>`;
  const cellXfsList = [
    xf(0, 0, 0),       // 0 PLAIN
    xf(0, 0, 1),       // 1 BORDER
    xf(1, 1, 1),       // 2 HEAD
    xf(1, 1, 1, 164),  // 3 DATE
    xf(1, 0, 0),       // 4 BOLD
    xf(4, 2, 1),       // 5 OFF (kırmızı)
    xf(2, 3, 1),       // 6 A_STYLE (sarı-kahve)
    xf(3, 4, 1),       // 7 B_STYLE (yeşil)
    xf(0, 5, 1),       // 8 BLOK A (mavi)
    xf(0, 6, 1),       // 9 BLOK B (sarı)
    xf(0, 7, 1),       // 10 BLOK C (turuncu)
    xf(5, 2, 1),       // 11 OFF_BOLD (kalın kırmızı)
    xf(6, 8, 1),       // 12 C_STYLE (mor)
  ];

  const files = {
    '[Content_Types].xml': `<Types xmlns="${NS}/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>`,
    '_rels/.rels': `<Relationships xmlns="${NS}/package/2006/relationships"><Relationship Id="rId1" Type="${NS}/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>`,
    'xl/workbook.xml': `<workbook xmlns="${ML}" xmlns:r="${NS}/officeDocument/2006/relationships"><sheets><sheet name="${sheetName}" sheetId="1" r:id="rId1"/></sheets></workbook>`,
    'xl/_rels/workbook.xml.rels': `<Relationships xmlns="${NS}/package/2006/relationships"><Relationship Id="rId1" Type="${NS}/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="${NS}/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>`,
    'xl/styles.xml': `<styleSheet xmlns="${ML}"><numFmts count="1"><numFmt numFmtId="164" formatCode="dd\\.mm\\.yyyy"/></numFmts><fonts count="7">${fontsXml}</fonts><fills count="${fillHex.length}">${fillsXml}</fills><borders count="2">${bordersXml}</borders><cellStyleXfs count="1"><xf/></cellStyleXfs><cellXfs count="${cellXfsList.length}">${cellXfsList.join('')}</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>`,
    'xl/worksheets/sheet1.xml': `<worksheet xmlns="${ML}"><sheetViews><sheetView workbookViewId="0"><pane xSplit="3" ySplit="2" topLeftCell="D3" state="frozen"/></sheetView></sheetViews><cols>${width(1, 1, 3)}${width(2, 2, 26)}${width(3, 3, 22)}${width(4, 10, 16)}${width(11, 13, 5)}${width(14, 14, 13)}${width(16, 16, 50)}</cols><sheetData>${sheetData}</sheetData><pageSetup orientation="landscape" paperSize="9"/></worksheet>`
  };
  const enc = new TextEncoder();
  return zipStore(Object.entries(files).map(([name, xml]) => ({ name, data: enc.encode('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n' + xml) })));
}
