'use client';
/* Onay bekleyenler: voucher raporları, kayıt belgesi ve eksik bilgi oturumları, en eski gönderilen üstte */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { fmtDT } from '../lib/util';
import { Empty, Loading, Msg, errText } from './ui';

export function OnayBekleyenler({ c, onOpen }) {
  const [list, setList] = useState(null); const [err, setErr] = useState('');
  useEffect(() => {
    const q = (t, cols) => supabase.from(t).select(cols).eq('status', 'bekliyor');
    Promise.all([q('checkin_reports', 'id,kontrol_tarihi,created_by,submitted_by,submitted_at,ozet'), q('kb_sessions', 'id,kontrol_tarihi,created_by,submitted_by,submitted_at'), q('eb_sessions', 'id,kontrol_tarihi,created_by,submitted_by,submitted_at')]).then(([v, k, e]) => {
      if (v.error || k.error || e.error) return setErr(errText(v.error || k.error || e.error));
      setList([...v.data.map(x => ({ ...x, mode: 'voucher', tur: 'Voucher kontrolü' })), ...k.data.map(x => ({ ...x, mode: 'kayit', tur: 'Kayıt belgesi kontrolü' })), ...e.data.map(x => ({ ...x, mode: 'eksik', tur: 'Eksik bilgi kontrolü' }))]
        .sort((a, b) => String(a.submitted_at).localeCompare(String(b.submitted_at))));
    });
  }, []);
  if (err) return <Msg>{err}</Msg>;
  if (!list) return <Loading />;
  if (!list.length) return <Empty title="Onay bekleyen kayıt yok">Onaya gönderilen raporlar ve oturumlar burada listelenir.</Empty>;
  return (<table className="rtable"><thead><tr><th>Tür</th><th>Kontrol tarihi</th><th>Gönderen</th><th>Gönderilme</th><th>Sonuç</th><th /></tr></thead><tbody>
    {list.map(r => (<tr key={r.mode + r.id}><td data-label="Tür">{r.tur}</td><td data-label="Kontrol tarihi">{r.kontrol_tarihi ? r.kontrol_tarihi.split('-').reverse().join('.') : '—'}</td>
      <td data-label="Gönderen">{c.names[r.submitted_by || r.created_by] || '—'}</td><td data-label="Gönderilme">{fmtDT(r.submitted_at)}</td>
      <td data-label="Sonuç">{r.ozet ? `${r.ozet.err ?? 0} hata · ${r.ozet.warn ?? 0} kontrol` : '—'}</td>
      <td className="act"><button type="button" className="btn sm" onClick={() => onOpen(r.mode, r.id)}>Aç</button></td></tr>))}
  </tbody></table>);
}
