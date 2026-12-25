/* pdf.js'i yükler. PDF ayrı bir worker'da okunur: büyük dosyada ekran donmaz. Worker yoksa (test) ana iş parçacığında. */
export async function loadPdfjs() {
  const pdfjs = await import('pdfjs-dist/legacy/build/pdf.min.mjs');
  if (typeof window !== 'undefined' && typeof Worker !== 'undefined') {
    pdfjs.GlobalWorkerOptions.workerPort ||= new Worker(new URL('pdfjs-dist/legacy/build/pdf.worker.min.mjs', import.meta.url), { type: 'module' });
  } else {
    globalThis.pdfjsWorker = await import('pdfjs-dist/legacy/build/pdf.worker.min.mjs');
  }
  return pdfjs;
}
