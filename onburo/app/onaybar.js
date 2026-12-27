'use client';
/* Onay durumu satırı: bekleyen kaydı yetkili kullanıcı onaylar veya sebep yazıp geri gönderir */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { fmtDT } from '../lib/util';
import { onaylayabilir } from '../lib/onay';
import { ask, toast, errText } from './ui';

/* rec: status / submitted_* / decided_* / durum_notu; who: kontrolü yapanların id'leri */
export function OnayBar({ c, tur, id, rec, who, onDone }) {
  const [note, setNote] = useState(''); const [busy, setBusy] = useState(false);
  const name = u => c.names[u] || '—';
  const profile = u => c.people.find(p => p.id === u) || { id: u };
  const decide = async ok => {
    if (ok && !(await ask({ title: 'Rapor onaylansın mı?', body: 'Onaylanan rapor kilitlenir, değiştirilemez.', confirm: 'Onayla' }))) return;
    setBusy(true);
    const { error } = await supabase.rpc('onay_karar', { p_tur: tur, p_id: id, p_onay: ok, p_not: note.trim() });
    setBusy(false);
    if (error) { toast(errText(error), { error: true }); return; }
    toast(ok ? 'Rapor onaylandı.' : 'Rapor geri gönderildi.'); setNote(''); onDone();
  };
  if (rec.status === 'onaylandi') return <div className="notice">✅ Onaylayan: {name(rec.decided_by)} · {fmtDT(rec.decided_at)}{rec.durum_notu && ` · ${rec.durum_notu}`}</div>;
  if (rec.status === 'geri') return <div className="notice is-warn" role="alert">Geri gönderildi ({name(rec.decided_by)}): {rec.durum_notu}. Düzeltip yeniden onaya gönderin.</div>;
  if (rec.status === 'iptal') return <div className="notice">İptal eden: {name(rec.decided_by)} · {rec.durum_notu}</div>;
  if (rec.status !== 'bekliyor') return null;
  const can = onaylayabilir(c.me, who.filter(Boolean).map(profile));
  return (<div className="card">
    <p><b>Onay bekliyor.</b> Gönderen: {name(rec.submitted_by)} · {fmtDT(rec.submitted_at)}</p>
    {can ? (<div className="inline">
      <button type="button" className="btn" disabled={busy} onClick={() => decide(true)}>Onayla</button>
      <input aria-label="Geri gönderme sebebi" placeholder="Geri gönderme sebebi" maxLength={300} value={note} onChange={e => setNote(e.target.value)} style={{ minWidth: 220 }} />
      <button type="button" className="btn ghost" disabled={busy || !note.trim()} onClick={() => decide(false)}>Geri gönder</button>
    </div>) : <p className="meta">Shift Leader, Süpervizör, Manager veya Yönetici onaylayabilir; kendi kontrolünü yalnızca Yönetici onaylar.</p>}
  </div>);
}
