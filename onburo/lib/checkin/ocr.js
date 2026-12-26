/* Taranmış (metin katmanı olmayan) PDF sayfalarını tarayıcıda OCR ile okur. Dosya hiçbir yere gönderilmez;
   OCR motoru ve dil dosyası /public/ocr altından sunulur. */
export function createOcr() {
  let worker = null;
  return {
    async read(page) {
      const vp = page.getViewport({ scale: 3 }); // ~216 dpi
      const canvas = document.createElement('canvas');
      canvas.width = Math.round(vp.width); canvas.height = Math.round(vp.height);
      await page.render({ canvasContext: canvas.getContext('2d'), viewport: vp }).promise;
      if (!worker) {
        const { createWorker } = await import('tesseract.js');
        worker = await createWorker('eng', 1, { workerPath: '/ocr/worker.min.js', corePath: '/ocr', langPath: '/ocr' });
        await worker.setParameters({ tessedit_pageseg_mode: '4', preserve_interword_spaces: '1' });
      }
      return (await worker.recognize(canvas)).data.text;
    },
    async close() { if (worker) { await worker.terminate(); worker = null; } }
  };
}
