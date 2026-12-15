/* Rapor modelinden A4 yatay PDF üretir (yazdırma penceresi açılmaz). Türkçe karakterler için DejaVu fontu gömülür.
   model: { title, fileName, status, meta: [[etiket, değer]], summary: [[etiket, sayı]], sections: [{ title, head, rows, empty }] } */
import { jsPDF } from 'jspdf';
import autoTable from 'jspdf-autotable';

export function buildPdf(model, fonts) {
  const doc = new jsPDF({ orientation: 'landscape', unit: 'mm', format: 'a4' });
  [['normal', 'DejaVuSans.ttf', fonts.normal], ['bold', 'DejaVuSans-Bold.ttf', fonts.bold]].forEach(([style, file, data]) => {
    doc.addFileToVFS(file, data); doc.addFont(file, 'DejaVu', style);
  });
  const left = 12, width = doc.internal.pageSize.getWidth() - 2 * left;
  const styles = { font: 'DejaVu', fontSize: 8.5, cellPadding: 1.8, lineColor: 150, lineWidth: 0.1, textColor: 17, overflow: 'linebreak' };
  const headStyles = { font: 'DejaVu', fontStyle: 'bold', fillColor: 232, textColor: 17 };
  const table = opts => { autoTable(doc, { theme: 'grid', margin: { left, right: left, bottom: 14 }, styles, headStyles, ...opts }); return doc.lastAutoTable.finalY; };

  doc.setFont('DejaVu', 'bold'); doc.setFontSize(16); doc.text(model.title, left, 16);
  doc.setFontSize(11); doc.text(`Durum: ${model.status.toLocaleUpperCase('tr-TR')}`, left + width, 16, { align: 'right' });
  let y = table({ startY: 21, head: [model.summary.map(s => s[0])], body: [model.summary.map(s => String(s[1]))], bodyStyles: { fontStyle: 'bold', fontSize: 13 } });
  y = table({ startY: y + 3, body: model.meta, columnStyles: { 0: { cellWidth: 48, fontStyle: 'bold' } } });
  for (const s of model.sections) {
    y += 9;
    if (y > doc.internal.pageSize.getHeight() - 30) { doc.addPage(); y = 16; }
    doc.setFont('DejaVu', 'bold'); doc.setFontSize(11); doc.text(s.title, left, y);
    if (s.rows.length) y = table({ startY: y + 2, head: [s.head], body: s.rows });
    else { y += 6; doc.setFont('DejaVu', 'normal'); doc.setFontSize(9); doc.text(s.empty, left, y); }
  }
  const pages = doc.getNumberOfPages();
  for (let i = 1; i <= pages; i++) {
    doc.setPage(i); doc.setFont('DejaVu', 'normal'); doc.setFontSize(8);
    doc.text(`Sayfa ${i} / ${pages}`, left + width, doc.internal.pageSize.getHeight() - 7, { align: 'right' });
  }
  return doc;
}
