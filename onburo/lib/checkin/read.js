/* Tarayıcıda PDF'ten metin çıkarır; dosya hiçbir yere yüklenmez. Küçük dosyalar için ayrı worker kullanılmaz (beo.js ile aynı yöntem). */
import { toLines } from '../beo.js';

export async function readPdfText(file) {
  const pdfjs = await import('pdfjs-dist/legacy/build/pdf.min.mjs');
  globalThis.pdfjsWorker = await import('pdfjs-dist/legacy/build/pdf.worker.min.mjs');
  const doc = await pdfjs.getDocument({ data: new Uint8Array(await file.arrayBuffer()), isEvalSupported: false }).promise;
  try {
    const pages = [];
    for (let n = 1; n <= doc.numPages; n++) pages.push(toLines((await (await doc.getPage(n)).getTextContent()).items).join('\n'));
    const text = pages.join('\n');
    if (!text.trim()) throw new Error('metin katmanı yok (taranmış belge desteklenmiyor)');
    return text;
  } finally { await doc.destroy(); }
}
