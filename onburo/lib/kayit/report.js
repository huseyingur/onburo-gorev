/* Kayıt Belgesi Kontrol PDF rapor modeli (saf; PDF'i lib/pdf.js çizer). */
import { DURUM } from '../onay.js';

const fmt = iso => (iso ? new Date(iso).toLocaleString('tr-TR', { timeZone: 'Europe/Nicosia', day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' }) : '—');
const day = d => (d ? d.split('-').reverse().join('.') : '—');
const SONUC = { uyumlu: 'Uyumlu', benzer: 'Benzer (onaylı)', farkli: 'Farklı kişi', listede_yok: 'Listede yok' };
const byTime = (a, b) => a.created_at.localeCompare(b.created_at);

/* sess: kb_sessions satırı; entries: kb_entries; rec: reconcile() sonucu */
export function kayitReport({ sess, entries, rec, nameOf = id => id || '—', now = new Date().toISOString() }) {
  const onaylar = entries.filter(e => e.tur === 'onay').sort(byTime);
  const istisnalar = entries.filter(e => e.tur === 'istisna').sort(byTime);
  const who = [...new Set(entries.map(e => e.created_by))].map(nameOf);
  const stamp = (id, at) => `${nameOf(id)} (${fmt(at)})`;
  return {
    title: 'Kayıt Belgesi Kontrol Raporu', fileName: `kayit-belgesi-kontrol-${sess.kontrol_tarihi || 'tarihsiz'}.pdf`, status: DURUM[sess.status],
    summary: [['Toplam giriş (oda)', rec.total], ['Uyuşan', rec.confirmed], ['Düzeltilen', rec.closedExceptions.length], ['Onaysız oda', rec.missing.length], ['Açık istisna', rec.openExceptions.length]],
    meta: [['Kontrol tarihi', day(sess.kontrol_tarihi)], ['Rapor tarihi ve saati', fmt(now)],
      ['Kontrolü yapan', who.join(', ') || nameOf(sess.created_by)],
      ['Onaya gönderen', sess.submitted_by ? stamp(sess.submitted_by, sess.submitted_at) : '—'],
      ['Onaylayan', sess.status === 'onaylandi' ? stamp(sess.decided_by, sess.decided_at) : '—'],
      ...(sess.durum_notu ? [[sess.status === 'iptal' ? 'İptal sebebi' : 'Yönetici notu', sess.durum_notu]] : [])],
    sections: [
      { title: "İstisnalar (belge var, PMS'te yok veya isim farklı)", head: ['Oda', 'Belgedeki isim', 'Sonuç', 'Anahtar', 'Kaydeden', 'Durum / Çözüm'], empty: 'İstisna kaydı yok.',
        rows: istisnalar.map(e => [e.oda_no, [e.girilen_isim, e.note].filter(Boolean).join('\n'), SONUC[e.sonuc] || e.sonuc,
          e.anahtar_verildi === null || e.anahtar_verildi === undefined ? '—' : e.anahtar_verildi ? 'Verildi' : 'Verilmedi', stamp(e.created_by, e.created_at),
          e.durum === 'kapandi' ? `KAPANDI: ${e.kapatma_notu || ''}\n${stamp(e.closed_by, e.closed_at)}` : 'AÇIK']) },
      { title: 'Belgesi onaylanmamış PMS odaları', head: ['Oda', 'Misafirler', 'Acenta'], rows: rec.missing.map(r => [r.room_no || '', r.guests || '', r.agency || '']), empty: 'Tüm PMS odaları için onaylı belge var.' },
      { title: 'Onaylanan odalar', head: ['Oda', 'Belgedeki isim', 'PMS ismi', 'Sonuç', 'Kontrol eden', 'Saat'], empty: 'Onaylanan oda yok.',
        rows: onaylar.map(e => [e.oda_no, e.girilen_isim, e.pms_isim || '—', SONUC[e.sonuc] || e.sonuc, nameOf(e.created_by), fmt(e.created_at)]) }
    ]
  };
}
