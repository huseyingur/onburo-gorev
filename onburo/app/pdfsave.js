/* PDF'i dosya olarak indirir. Kütüphane ve fontlar yalnızca ilk indirmede yüklenir. */
import { toast } from './ui';

let fonts;
const base64 = async url => {
  const r = await fetch(url);
  if (!r.ok) throw new Error('Yazı tipi yüklenemedi.');
  const bytes = new Uint8Array(await r.arrayBuffer());
  let s = '';
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(s);
};

export async function savePdf(model) {
  try {
    const { buildPdf } = await import('../lib/pdf');
    if (!fonts) {
      const [normal, bold] = await Promise.all([base64('/fonts/DejaVuSans.ttf'), base64('/fonts/DejaVuSans-Bold.ttf')]);
      fonts = { normal, bold };
    }
    buildPdf(model, fonts).save(model.fileName);
  } catch (e) { toast(`PDF oluşturulamadı: ${e.message || e}`, { error: true }); }
}
