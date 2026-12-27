/* Tarayıcıda PDF'ten metin çıkarır; dosya hiçbir yere yüklenmez. */
import { loadPdfjs } from '../pdfjs.js';
import { toLines } from '../beo.js';

export async function readPdfText(file, ocr = null) {
  const pdfjs = await loadPdfjs();
  const doc = await pdfjs.getDocument({ data: new Uint8Array(await file.arrayBuffer()), isEvalSupported: false }).promise;
  try {
    const pages = [];
    for (let n = 1; n <= doc.numPages; n++) pages.push(toLines((await (await doc.getPage(n)).getTextContent()).items).join('\n'));
    const text = pages.join('\n');
    if (text.trim()) return text;
    if (!ocr) throw new Error('metin katmanı yok (taranmış belge)');
    const scans = [];
    for (let n = 1; n <= Math.min(doc.numPages, 2); n++) scans.push(await ocr.read(await doc.getPage(n)));
    return '[[OCR]]\n' + scans.join('\n');
  } finally { await doc.destroy(); }
}
