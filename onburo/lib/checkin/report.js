/* "PDF Rapor": yazdırmaya hazır, bağımsız bir HTML sayfası üretir (A4 yatay). Tarayıcının yazdır > "PDF olarak kaydet" seçeneği
   sistem fontlarını (Türkçe karakterler dahil) PDF'e gömer; ek kütüphane gerekmez. Saf fonksiyon: React / DOM yok. */

export const PRINT_CSS = `
@page{size:A4 landscape;margin:14mm 12mm 16mm;@bottom-right{content:"Sayfa " counter(page) " / " counter(pages);font:9pt sans-serif;color:#555}}
*{box-sizing:border-box}body{font:10pt/1.35 "Noto Sans","Roboto","Segoe UI",Arial,sans-serif;color:#111;margin:0}
h1{font-size:18pt;margin:0 0 2mm}h2{font-size:12pt;margin:7mm 0 2mm}.meta{color:#444;margin:0 0 1mm}
.sum{display:flex;gap:6mm;margin:4mm 0}.sum div{border:1px solid #999;border-radius:3px;padding:2mm 5mm;min-width:30mm}.sum b{display:block;font-size:16pt}
table{width:100%;border-collapse:collapse;table-layout:fixed;margin-bottom:2mm}th,td{border:1px solid #999;padding:1.5mm 2mm;text-align:left;vertical-align:top;overflow-wrap:anywhere;word-break:break-word}
th{background:#e8e8e8}thead{display:table-header-group}tr{break-inside:avoid}
th:nth-child(1),td:nth-child(1){width:22mm}th:nth-child(2),td:nth-child(2){width:24mm}
.b{font-weight:700;font-size:8.5pt}.b.err{color:#b00020}.b.warn{color:#8a5a00}.b.ok{color:#1b6e2d}.empty{color:#555}
.sign{display:flex;justify-content:space-between;margin-top:14mm;break-inside:avoid}.sign div{width:46%;border-top:1px solid #000;padding-top:2mm}
`;
export const esc = s => String(s ?? '').replace(/[&<>"']/g, ch => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[ch]));
const LABEL = { err: 'HATA', warn: 'KONTROL', ok: 'UYUMLU' };
const TRACK = { bildirildi: 'Bildirildi', duzeltildi: 'Düzeltildi', onaylandi: 'Onaylandı' };
const fmtDate = iso => { const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso || ''); return m ? `${m[3]}.${m[2]}.${m[1]}` : (iso || '—'); };

const table = (head, body, empty) => body.length
  ? `<table><thead><tr>${head.map(h => `<th>${esc(h)}</th>`).join('')}</tr></thead><tbody>${body.map(r => `<tr>${r.map(c => `<td>${c}</td>`).join('')}</tr>`).join('')}</tbody></table>`
  : `<p class="empty">${esc(empty)}</p>`;

const diffText = r => (r.diffs || []).map(d => esc(d.text)).join('<br>') + (r.track ? `<br><i>${esc(TRACK[r.track] || '')}${r.note ? ': ' + esc(r.note) : ''}</i>` : '');
const sortRows = rows => [...rows].sort((a, b) => ['err', 'warn', 'ok'].indexOf(a.status) - ['err', 'warn', 'ok'].indexOf(b.status));

/* mode: 'issues' (varsayılan, yalnızca uyuşmazlıklar) | 'all' */
export function buildReportHtml({ date, createdAt, user, summary, rows, mode = 'issues' }) {
  const matches = rows.filter(r => r.kind === 'match' && (mode === 'all' || r.status !== 'ok'));
  const unmatched = rows.filter(r => r.kind === 'unmatched' && (mode === 'all' || r.status !== 'ok'));
  const st = r => `<span class="b ${r.status}">${LABEL[r.status]}</span>`;
  const main = table(['Durum', 'Oda No', 'Voucher No', 'Misafirler', 'Farklar'],
    sortRows(matches).map(r => [st(r), esc(r.room_no), esc(r.voucher_no), esc(r.guests), diffText(r)]),
    mode === 'all' ? 'Kayıt yok.' : 'Uyuşmazlık yok.');
  const unm = table(['Durum', 'Oda No', 'Voucher No / Dosya', 'Misafirler', 'Açıklama'],
    sortRows(unmatched).map(r => [st(r), esc(r.room_no), esc(r.voucher_no), esc(r.guests), diffText(r)]), 'Eşleşmeyen kayıt yok.');
  return `<!doctype html><html lang="tr"><head><meta charset="utf-8"><title>Check-in Kontrol Raporu ${esc(fmtDate(date))}</title><style>${PRINT_CSS}</style></head><body>
<h1>Check-in Kontrol Raporu</h1>
<p class="meta">Kontrol tarihi: <b>${esc(fmtDate(date))}</b> · Oluşturulma: ${esc(createdAt)} · Hazırlayan kullanıcı: ${esc(user)} · Kapsam: ${mode === 'all' ? 'Tümü' : 'Sadece uyuşmazlıklar'}</p>
<div class="sum"><div><b>${summary.total}</b>Toplam kayıt</div><div><b>${summary.ok}</b>Uyuşan</div><div><b>${summary.warn}</b>Kontrol et</div><div><b>${summary.err}</b>Uyuşmayan</div></div>
<h2>${mode === 'all' ? 'Kayıtlar' : 'Uyuşmazlıklar'}</h2>${main}
<h2>Eşleşmeyenler</h2>${unm}
<div class="sign"><div>Hazırlayan:</div><div>Yönetici onayı:</div></div>
</body></html>`;
}
