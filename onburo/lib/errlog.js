// Ekran hatalarını kaydetme (saf kısım): aynı hata bir kez, oturumda en çok 5 kayıt, metinler kısaltılır.
// Kayıt işlemi hiçbir zaman yeni bir hata üretmez.
const NOISE = /ResizeObserver loop/;

export function createErrorLogger({ send, page, max = 5 }) {
  const seen = new Set();
  return async error => {
    try {
      if (!error) return;
      const message = String(error.message ? `${error.name || 'Error'}: ${error.message}` : error).slice(0, 500);
      if (NOISE.test(message) || seen.has(message) || seen.size >= max) return;
      seen.add(message);
      await send({ page: String(page() || '').slice(0, 200), message, stack: String(error.stack || '').slice(0, 4000) });
    } catch { /* kayıt başarısızsa yoksay */ }
  };
}
