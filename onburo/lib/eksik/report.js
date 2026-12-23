/* Eksik Bilgi Kontrol PDF rapor modeli (saf; PDF'i lib/pdf.js çizer). Biçim lib/kayit/report.js ile aynı. */
import { DURUM } from '../onay.js';

const fmt = iso => (iso ? new Date(iso).toLocaleString('tr-TR', { timeZone: 'Europe/Nicosia', day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' }) : '—');
const day = d => (d ? d.split('-').reverse().join('.') : '—');
const EKSIK = { kimlik: 'Kimlik', telefon: 'Telefon' };
const SONUC = { dolu: 'Dolu', hala_eksik: 'Hâlâ eksik', bulunamadi: 'Güncel raporda bulunamadı', yok: 'Doğrulanmadı (güncel rapora girmedi)' };
const eksikText = list => list.map(f => EKSIK[f] || f).join(', ') || '—';

/* sess: eb_sessions satırı (guncel = verifyCompleted çıktısı veya null); items: findMissing().items; entries: eb_entries */
export function eksikReport({ sess, items, entries, nameOf = id => id || '—', now = new Date().toISOString() }) {
  const by = Object.fromEntries(entries.map(e => [e.satir_key, e]));
  const res = Object.fromEntries((sess.guncel || []).map(g => [g.key, g]));
  const done = items.filter(i => by[i.key]?.tamamlandi);
  const open = items.filter(i => !by[i.key]?.tamamlandi);
  const verified = i => (res[i.key] ? res[i.key].sonuc : sess.guncel ? 'yok' : null); // güncel rapor yüklenmişken sonucu olmayan kayıt doğrulanmamıştır
  const bad = done.filter(i => verified(i) && verified(i) !== 'dolu');
  const good = done.filter(i => !bad.includes(i));
  const stamp = (id, at) => `${nameOf(id)} (${fmt(at)})`;
  const who = [...new Set(entries.map(e => e.updated_by).filter(Boolean))].map(nameOf);
  return {
    title: 'Eksik Bilgi Kontrol Raporu', fileName: `eksik-bilgi-kontrol-${sess.kontrol_tarihi || 'tarihsiz'}.pdf`, status: DURUM[sess.status],
    summary: [['Kontrol edilen kişi', items.length], ['Tamamlandı', done.length], ['Doğrulandı', good.filter(i => verified(i) === 'dolu').length], ['Doğrulanamadı', bad.length], ['Tamamlanmadı', open.length]],
    meta: [['Kontrol tarihi', day(sess.kontrol_tarihi)], ['Rapor tarihi ve saati', fmt(now)],
      ['Kontrolü yapan', who.join(', ') || nameOf(sess.created_by)],
      ['Onaya gönderen', sess.submitted_by ? stamp(sess.submitted_by, sess.submitted_at) : '—'],
      ['Onaylayan', sess.status === 'onaylandi' ? stamp(sess.decided_by, sess.decided_at) : '—'],
      ...(sess.durum_notu ? [[sess.status === 'iptal' ? 'İptal sebebi' : 'Yönetici notu', sess.durum_notu]] : [])],
    sections: [
      { title: 'Doğrulanamadı', head: ['Oda', 'Misafir', 'Eksik', 'Güncel sonuç', 'Neden'], empty: 'Tamamlandı denen kayıtların hepsi güncel raporda doğrulandı.',
        rows: bad.map(i => [i.room_no, i.guest, eksikText(i.eksik), SONUC[verified(i)] + (res[i.key]?.eksik.length ? ` (${eksikText(res[i.key].eksik)})` : ''), by[i.key].neden || '—']) },
      { title: 'Tamamlanmadı', head: ['Oda', 'Misafir', 'Market', 'Eksik', 'Neden'], empty: 'Tüm eksikler tamamlandı.',
        rows: open.map(i => [i.room_no, i.guest, i.market || '—', eksikText(i.eksik), by[i.key]?.neden || '—']) },
      { title: 'Tamamlananlar', head: ['Oda', 'Misafir', 'Eksikti', 'İşaretleyen', 'Saat'], empty: 'Tamamlanan kayıt yok.',
        rows: good.map(i => [i.room_no, i.guest, eksikText(i.eksik), nameOf(by[i.key].updated_by), fmt(by[i.key].updated_at)]) }
    ]
  };
}
