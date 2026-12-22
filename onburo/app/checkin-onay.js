'use client';
/* Onay bekleyenler: voucher raporları, kayıt belgesi ve eksik bilgi oturumları, en eski gönderilen üstte.
   Aynı liste Vardiyayı Kapat ekranındaki "Onay bekleyen kontroller" kartında da kullanılır. */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { fmtDT } from '../lib/util';
import { sira } from '../lib/onay';
import { Empty, Loading, Msg, errText } from './ui';

const day = d => (d ? d.split('-').reverse().join('.') : '—');

/* Onay bekleyen tüm kontroller: { mode: 'voucher'|'kayit'|'eksik', id, tur, kontrol_tarihi, submitted_by, created_by, submitted_at, ozet? } */
export function usePendingChecks(ver) {
  const [list, setList] = useState(null); const [err, setErr] = useState('');
  useEffect(() => {
    const q = (t, cols) => supabase.from(t).select(cols).eq('status', 'bekliyor');
    Promise.all([q('checkin_reports', 'id,kontrol_tarihi,created_by,submitted_by,submitted_at,ozet'), q('kb_sessions', 'id,kontrol_tarihi,created_by,submitted_by,submitted_at'), q('eb_sessions', 'id,kontrol_tarihi,created_by,submitted_by,submitted_at')]).then(([v, k, e]) => {
      if (v.error || k.error) return setErr(errText(v.error || k.error));
      const eb = e.error ? [] : e.data; // v69 henüz çalıştırılmadıysa voucher ve kayıt listeleri yine görünür
      setList([...v.data.map(x => ({ ...x, mode: 'voucher', tur: 'Voucher kontrolü' })), ...k.data.map(x => ({ ...x, mode: 'kayit', tur: 'Kayıt belgesi kontrolü' })), ...eb.map(x => ({ ...x, mode: 'eksik', tur: 'Eksik bilgi kontrolü' }))]
        .sort((a, b) => String(a.submitted_at).localeCompare(String(b.submitted_at))));
    });
  }, [ver]);
  return { list, err };
}

export function OnayBekleyenler({ c, onOpen }) {
  const { list, err } = usePendingChecks(c.ver);
  if (err) return <Msg>{err}</Msg>;
  if (!list) return <Loading />;
  if (!list.length) return <Empty title="Onay bekleyen kayıt yok">Onaya gönderilen raporlar ve oturumlar burada listelenir.</Empty>;
  return (<table className="rtable"><thead><tr><th>Tür</th><th>Kontrol tarihi</th><th>Gönderen</th><th>Gönderilme</th><th>Sonuç</th><th /></tr></thead><tbody>
    {list.map(r => (<tr key={r.mode + r.id}><td data-label="Tür">{r.tur}</td><td data-label="Kontrol tarihi">{day(r.kontrol_tarihi)}</td>
      <td data-label="Gönderen">{c.names[r.submitted_by || r.created_by] || '—'}</td><td data-label="Gönderilme">{fmtDT(r.submitted_at)}</td>
      <td data-label="Sonuç">{r.ozet ? `${r.ozet.err ?? 0} hata · ${r.ozet.warn ?? 0} kontrol` : '—'}</td>
      <td className="act"><button type="button" className="btn sm" onClick={() => onOpen(r.mode, r.id)}>Aç</button></td></tr>))}
  </tbody></table>);
}

/* Vardiyayı Kapat: süpervizör ve üstü tüm bekleyenleri, diğerleri yalnız kendi gönderdiklerini görür.
   Bağlantı ilgili kontrolü açar; PDF raporu orada indirilir. Kapatmayı engellemez. */
export function PendingChecksCard({ c }) {
  const { list, err } = usePendingChecks(c.ver);
  if (err) return <Msg>{err}</Msg>;
  if (!list) return null;
  const mine = sira(c.me) >= 2 ? list : list.filter(r => (r.submitted_by || r.created_by) === c.me.id);
  return (<div className="card">
    <h2 style={{ marginTop: 0 }}>Onay bekleyen kontroller ve raporlar</h2>
    {!mine.length ? <p className="meta">Onay bekleyen kontrol yok.</p> : (
      <table className="rtable"><thead><tr><th>Tür</th><th>Kontrol tarihi</th><th>Gönderen</th><th>Gönderilme</th><th /></tr></thead><tbody>
        {mine.map(r => (<tr key={r.mode + r.id}><td data-label="Tür">{r.tur}</td><td data-label="Kontrol tarihi">{day(r.kontrol_tarihi)}</td>
          <td data-label="Gönderen">{c.names[r.submitted_by || r.created_by] || '—'}</td><td data-label="Gönderilme">{fmtDT(r.submitted_at)}</td>
          <td className="act"><a className="btn sm" href={`#checkin/${r.mode}/${r.id}`}>Rapor ve kontrol sayfası</a></td></tr>))}
      </tbody></table>)}
  </div>);
}
