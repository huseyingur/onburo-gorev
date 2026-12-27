/* Voucher kontrolü PDF rapor modeli (saf; PDF'i lib/pdf.js çizer). */
import { DURUM } from '../onay.js';

const LABEL = { err: 'HATA', warn: 'KONTROL', ok: 'UYUMLU' };
const TRACK = { bildirildi: 'Bildirildi', duzeltildi: 'Düzeltildi', onaylandi: 'Onaylandı' };
const fmtDate = iso => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || ''); return m ? `${m[3]}.${m[2]}.${m[1]}` : (iso || '—'); };

const diffText = r => [...(r.diffs || []).map(d => d.text), r.track ? `${TRACK[r.track] || ''}${r.note ? ': ' + r.note : ''}` : ''].filter(Boolean).join('\n');
const sortRows = rows => [...rows].sort((a, b) => ['err', 'warn', 'ok'].indexOf(a.status) - ['err', 'warn', 'ok'].indexOf(b.status));
const line = r => [LABEL[r.status], r.room_no || '', r.agency || r.template || '', r.voucher_no || '', r.guests || '', diffText(r)];

/* mode: 'issues' (varsayılan) | 'all'. who / approver: 'Ad (tarih saat)' metinleri */
export function voucherReport({ date, now, summary, rows, mode = 'issues', status = 'taslak', who, approver, note }) {
  const pick = kind => sortRows(rows.filter(r => r.kind === kind && (mode === 'all' || r.status !== 'ok'))).map(line);
  return {
    title: 'Voucher Kontrol Raporu', fileName: `voucher-kontrol-${date || 'tarihsiz'}.pdf`, status: DURUM[status],
    summary: [['Toplam giriş', summary.total], ['Uyuşan', summary.ok], ['Kontrol et', summary.warn], ['Uyuşmayan', summary.err], ['Düzeltilen', rows.filter(r => r.track === 'duzeltildi').length]],
    meta: [['Kontrol tarihi', fmtDate(date)], ['Rapor tarihi ve saati', now], ['Kontrolü yapan', who || '—'], ['Onaylayan', approver || '—'],
      ['Kapsam', mode === 'all' ? 'Tümü' : 'Sadece uyuşmazlıklar'], ...(note ? [['Yönetici notu', note]] : [])],
    sections: [
      { title: mode === 'all' ? 'Kayıtlar' : 'Uyuşmazlıklar', head: ['Durum', 'Oda No', 'Acenta', 'Voucher No', 'Misafirler', 'Farklar'], rows: pick('match'), empty: mode === 'all' ? 'Kayıt yok.' : 'Uyuşmazlık yok.' },
      { title: 'Eşleşmeyenler', head: ['Durum', 'Oda No', 'Acenta', 'Voucher No / Dosya', 'Misafirler', 'Açıklama'], rows: pick('unmatched'), empty: 'Eşleşmeyen kayıt yok.' }
    ]
  };
}
