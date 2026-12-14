/* Kayıt Belgesi Kontrol raporu: yazdırmaya hazır bağımsız HTML (A4 yatay). Tarayıcıdan "PDF olarak kaydet" ile PDF alınır. */
import { esc, PRINT_CSS } from '../checkin/report.js';

const fmt = iso => (iso ? new Date(iso).toLocaleString('tr-TR', { timeZone: 'Europe/Nicosia', day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' }) : '—');
const day = d => (d ? d.split('-').reverse().join('.') : '—');
const SONUC = { uyumlu: 'Uyumlu', benzer: 'Benzer (onaylı)', farkli: 'Farklı kişi', listede_yok: 'Listede yok' };
const table = (head, rows, empty) => rows.length
  ? `<table><thead><tr>${head.map(h => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows.map(r => `<tr>${r.map(c => `<td>${c}</td>`).join('')}</tr>`).join('')}</tbody></table>`
  : `<p class="empty">${esc(empty)}</p>`;

/* sess: kb_sessions satırı; entries: kb_entries; rec: reconcile() sonucu */
export function buildKayitReportHtml({ sess, entries, rec, preparedBy, nameOf = id => id || '—', now = new Date().toISOString() }) {
  const onaylar = entries.filter(e => e.tur === 'onay').sort((a, b) => a.created_at.localeCompare(b.created_at));
  const istisnalar = entries.filter(e => e.tur === 'istisna').sort((a, b) => a.created_at.localeCompare(b.created_at));
  const istisnaRows = istisnalar.map(e => [
    esc(e.oda_no), esc(e.girilen_isim) + (e.note ? `<br><i>${esc(e.note)}</i>` : ''), esc(SONUC[e.sonuc] || e.sonuc),
    e.anahtar_verildi === null || e.anahtar_verildi === undefined ? '—' : e.anahtar_verildi ? 'Verildi' : 'Verilmedi',
    `${esc(nameOf(e.created_by))}<br>${esc(fmt(e.created_at))}`,
    e.durum === 'kapandi' ? `<span class="b ok">KAPANDI</span><br>${esc(e.kapatma_notu || '')}<br>${esc(nameOf(e.closed_by))} ${esc(fmt(e.closed_at))}` : '<span class="b err">AÇIK</span>'
  ]);
  const status = sess.status === 'kapali' ? `Kapalı (${esc(nameOf(sess.closed_by))} ${esc(fmt(sess.closed_at))})` : 'Açık';
  return `<!doctype html><html lang="tr"><head><meta charset="utf-8"><title>Kayıt Belgesi Kontrol Raporu ${esc(day(sess.kontrol_tarihi))}</title><style>${PRINT_CSS}</style></head><body>
<h1>Kayıt Belgesi Kontrol Raporu</h1>
<p class="meta">Tarih: <b>${esc(day(sess.kontrol_tarihi))}</b> · Vardiya oturumu: ${status} · Başlatan: ${esc(nameOf(sess.created_by))} (${esc(fmt(sess.created_at))}) · Rapor: ${esc(preparedBy)} ${esc(fmt(now))}</p>
<div class="sum"><div><b>${rec.total}</b>PMS giriş odası</div><div><b>${rec.confirmed}</b>Onaylanan oda</div><div><b>${rec.missing.length}</b>Belgesi onaysız oda</div><div><b>${rec.openExceptions.length}</b>Açık istisna</div><div><b>${rec.closedExceptions.length}</b>Kapanan istisna</div></div>
<h2>İstisnalar (belge var, PMS'te yok veya isim farklı)</h2>${table(['Oda', 'Belgedeki isim', 'Sonuç', 'Anahtar', 'Kaydeden', 'Durum / Çözüm'], istisnaRows, 'İstisna kaydı yok.')}
<h2>Belgesi onaylanmamış PMS odaları</h2>${table(['Oda', 'Misafirler', 'Acenta'], rec.missing.map(r => [esc(r.room_no), esc(r.guests), esc(r.agency)]), 'Tüm PMS odaları için onaylı belge var.')}
<h2>Onaylanan odalar</h2>${table(['Oda', 'Belgedeki isim', 'PMS ismi', 'Sonuç', 'Onaylayan', 'Saat'], onaylar.map(e => [esc(e.oda_no), esc(e.girilen_isim), esc(e.pms_isim || '—'), esc(SONUC[e.sonuc] || e.sonuc), esc(nameOf(e.created_by)), esc(fmt(e.created_at))]), 'Onaylanan oda yok.')}
<div class="sign"><div>Hazırlayan:</div><div>Yönetici onayı:</div></div>
</body></html>`;
}
