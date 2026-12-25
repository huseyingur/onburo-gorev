/* Satış'tan gelen grup BEO PDF'ini grup formu alanlarına çevirir. Okunamayan alan boş kalır. */
import { loadPdfjs } from './pdfjs.js';
const TR_FROM = 'İIıŞşĞğÜüÖöÇç';
const TR_TO = 'iiissgguuoocc';
// Karakter sayısını korur: sadeleşmiş metindeki konum, asıl metinde de aynıdır
const fold = s => String(s ?? '').replace(/[İIıŞşĞğÜüÖöÇç]/g, ch => TR_TO[TR_FROM.indexOf(ch)]).toLowerCase();
export const beoKey = s => fold(s).replace(/\s+/g, ' ').trim();

const iso = (d, m, y) => `${y.length === 2 ? '20' + y : y}-${m.padStart(2, '0')}-${d.padStart(2, '0')}`;
const DATE = String.raw`(\d{1,2})\.(\d{1,2})\.(\d{4}|\d{2})`;

/* PDF metin parçalarını satırlara dizer (yukarıdan aşağı, soldan sağa) */
export function toLines(items) {
  const rows = [];
  for (const it of items) {
    if (!it.str.trim()) continue;
    const x = it.transform[4], y = it.transform[5];
    let row = rows.find(r => Math.abs(r.y - y) < 3);
    if (!row) rows.push(row = { y, parts: [] });
    row.parts.push({ x, end: x + it.width, str: it.str });
  }
  return rows.sort((a, b) => b.y - a.y).map(r => r.parts.sort((a, b) => a.x - b.x)
    .reduce((s, p, i, all) => s + (i && p.x - all[i - 1].end > 1 ? ' ' : '') + p.str, '').replace(/\s+/g, ' ').trim());
}

export function parseBeo(lines) {
  const f = lines.map(fold);
  const text = lines.join('\n'), ftext = f.join('\n');
  const find = re => { const m = ftext.match(re); return m ? m[1] : ''; };

  const head = f.findIndex(l => l.includes('operasyon detaylari'));
  const title = lines.slice(head + 1).find(Boolean) || '';
  const cut = title.indexOf('//');
  const agency = cut < 0 ? '' : title.slice(0, cut).trim();
  const name = cut < 0 ? title.trim() : title.slice(cut + 2).trim();

  const range = ftext.match(new RegExp(`${DATE}\\s*[-–]\\s*${DATE}`));
  const arrival = range ? iso(range[1], range[2], range[3]) : '';
  const departure = range ? iso(range[4], range[5], range[6]) : '';

  // İmza yetkilisi adları: "imza yetkisi X ve Y‘ e aittir"
  const signRe = /imza yetkisi\s+([\s\S]+?)\s*[‘’'`´]/;
  const sm = ftext.match(signRe);
  let contacts = '';
  if (sm) {
    const at = sm.index + sm[0].indexOf(sm[1]);
    contacts = text.slice(at, at + sm[1].length).replace(/\s+/g, ' ').split(/\s+ve\s+|\s*,\s*/i).join(', ');
  }
  const phone = (ftext.slice(Math.max(0, ftext.lastIndexOf('iletisim'))).match(/\+?\d[\d ()-]{8,}\d/) || [''])[0];

  // Operasyon akışı: yemek ve giriş-çıkış dışındaki satırlar etkinliktir
  const events = [];
  let day = '', inFlow = false;
  lines.forEach((l, i) => {
    if (f[i].includes('operasyon akisi')) { inFlow = true; return; }
    if (!inFlow) return;
    if (/^h ?& ?k$|^f ?- ?o$/.test(f[i])) { inFlow = false; return; }
    const d = l.match(new RegExp(`^${DATE}$`));
    if (d) { day = `${d[1].padStart(2, '0')}.${d[2].padStart(2, '0')}`; return; }
    const t = l.match(/^(\d{1,2}:\d{2}(?:\s*[-–]\s*\d{1,2}:\d{2})?)\s+(.+)$/);
    if (t && !/kahvalti|ogle yemegi|aksam yemegi|misafir giris/.test(f[i])) events.push(`${day} ${t[1]} ${t[2]}`.trim());
  });

  // F-O bölümü: F-B başlığına kadar; satır kaymaları birleştirilir
  const fo = [];
  const from = f.findIndex(l => /^f ?- ?o$/.test(l));
  if (from >= 0) {
    for (let i = from + 1; i < lines.length && !/^f ?- ?b$/.test(f[i]); i++) {
      if (fo.length && !/[.!:]$/.test(fo.at(-1))) fo[fo.length - 1] += ' ' + lines[i];
      else if (lines[i]) fo.push(lines[i]);
    }
  }

  const concept = (lines.map((l, i) => (f[i].match(/^konsept\s+(\S.*?)(?:\s+acenta.*)?$/) ? l.replace(/^\S+\s+/, '').replace(/\s+ACENTA.*$/i, '') : '')).find(Boolean) || '');
  const free = find(/free oda\s*:?\s*(\d+)/);
  const meeting = f.findIndex(l => /^toplanti\s+.*kisi sayisi\s+\d+/.test(l));
  const note = [
    concept && `Konsept: ${concept}`,
    free && `Free oda: ${free}`,
    meeting >= 0 && `Toplantı: ${lines[meeting].replace(/^\S+\s+/, '')}`,
    fo.length && `F-O:\n${fo.join('\n')}`,
    contacts && `İmza yetkisi: ${contacts}`,
  ].filter(Boolean).join('\n');

  return {
    name, agency, arrival, departure,
    rooms: find(/oda sayisi\D{0,40}?(\d+)\s*oda/) || find(/(\d+) oda\b/),
    pax: find(/(\d+)\s*pax/),
    agency_contact_name: contacts, agency_contact: phone.trim(),
    has_meeting: /toplanti/.test(ftext),
    meal_payer: /ekstra kahvalti[^.]*acente[^.]*garanti/.test(ftext.replace(/\n/g, ' ')) ? 'agency' : '',
    events: events.join('\n'), note,
  };
}

/* Tarayıcıda PDF okur; dosya hiçbir yere yüklenmez. */
export async function readBeo(file) {
  const pdfjs = await loadPdfjs();
  const doc = await pdfjs.getDocument({ data: new Uint8Array(await file.arrayBuffer()), isEvalSupported: false }).promise;
  const lines = [];
  for (let n = 1; n <= doc.numPages; n++) lines.push(...toLines((await (await doc.getPage(n)).getTextContent()).items));
  await doc.destroy();
  if (!lines.length) throw new Error('PDF içinde metin bulunamadı (taranmış belge desteklenmiyor).');
  return parseBeo(lines);
}
