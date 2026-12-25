/* Eğitim Programlar ekranındaki satır özetleri (saf fonksiyonlar, Node'da test edilir). */
import { GROUPS } from '../util.js';
import { havuzSayisi } from './taslak.js';

export const DURUM_ADI = { taslak: 'Taslak', yayinda: 'Yayında', degisiklik: 'Değişiklik var' };

// Program adı boşsa pozisyon adı kullanılır ("Resepsiyonist programı")
export const programAdi = (p) => p.name || `${GROUPS[p.user_group]?.label ?? p.user_group} programı`;

const nesne = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);

// bolum: egitim_sections satırı; taslak: egitim_drafts satırı ({ body }) veya undefined; canliHavuz: bölümün arşivsiz soru sayısı.
// Bölümün "son hali" taslağı varsa taslaktır (süre, test, havuz oradan gelir); yayındaki bölümün başlığı yayındakidir.
// durum: 'taslak' (yayınlanmamış) | 'yayinda' | 'degisiklik' (yayında ve taslağı var).
export function bolumOzeti(bolum, taslak, canliHavuz) {
  const body = taslak && nesne(taslak.body) ? taslak.body : null;
  const durum = !bolum.published_at ? 'taslak' : taslak ? 'degisiklik' : 'yayinda';
  const yazilan = body && typeof body.title === 'string' ? body.title.trim() : '';
  const baslik = bolum.published_at ? bolum.title : (yazilan || bolum.title);
  const hedefGun = body && Number.isInteger(body.target_days) ? body.target_days : bolum.target_days;
  const testSoru = body && Number.isInteger(body.test_size) ? body.test_size : bolum.test_size;
  const havuz = taslak ? havuzSayisi(body) : canliHavuz;
  return { durum, baslik, hedefGun, testSoru, havuz, uyari: havuz < testSoru ? `Havuz ${havuz}, test ${testSoru}` : '' };
}
