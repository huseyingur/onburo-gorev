/* Adres çubuğu (#anahtar/devam) bölme. Sayfa anahtarı ilk eğik çizgiye kadardır; gerisi sayfanın kendi alt adresidir
   (örn. "#wiki/acil" → { key: 'wiki', rest: 'acil' }). Başındaki # olsa da olmasa da çalışır. */
export function splitHash(hash) {
  const h = typeof hash === 'string' ? hash.replace(/^#/, '') : '';
  const i = h.indexOf('/');
  return i === -1 ? { key: h, rest: '' } : { key: h.slice(0, i), rest: h.slice(i + 1) };
}
