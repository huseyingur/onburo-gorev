'use client';
/* Vardiya Kontrolleri girişi: her kontrol için bugünkü durum kartı */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { opDayStr } from '../lib/util';
import { DURUM, sira } from '../lib/onay';
import { kartDurumu } from '../lib/kontrol/durum';
import { TABLO, TUR_ADI, BADGE, trDate } from './kontrol-ortak';
import { ilerlemeler } from '../lib/kontrol/oku';
import { Loading, Msg, errText } from './ui';

export function KontrolGiris({ c, pendingCount, onAc }) {
  const [kartlar, setKartlar] = useState(null); const [err, setErr] = useState('');
  const gun = opDayStr();
  useEffect(() => {
    let live = true;
    Promise.all(Object.keys(TABLO).map(async tur => {
      const q = () => supabase.from(TABLO[tur]).select('id,kontrol_tarihi,status,created_at').neq('status', 'iptal');
      const [son, acik] = await Promise.all([q().eq('kontrol_tarihi', gun), q().in('status', ['acik', 'geri']).lt('kontrol_tarihi', gun)]);
      if (son.error || acik.error) throw son.error || acik.error;
      const d = kartDurumu([...son.data, ...acik.data], gun);
      const il = d.bugun ? (await ilerlemeler(supabase, tur, [d.bugun.id]))[d.bugun.id] : null;
      return { tur, ...d, il };
    })).then(x => { if (live) setKartlar(x); }).catch(e => { if (live) setErr(errText(e)); });
    return () => { live = false; };
  }, [gun, c.ver]);
  return (<>
    <div className="toolbar">
      <span className="meta">Bugün: {trDate(gun)}</span>
      {sira(c.me) >= 2 && <button type="button" className="btn ghost sm" onClick={() => onAc('onay')}>Onay bekleyenler{pendingCount ? ` (${pendingCount})` : ''}</button>}
      <button type="button" className="btn ghost sm" onClick={() => onAc('ayar')}>Ayarlar</button>
    </div>
    {err ? <Msg>{err}</Msg> : !kartlar ? <Loading /> : (
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(230px,1fr))', gap: 'var(--s3)' }}>
        {kartlar.map(({ tur, bugun, yeni, eskiAcik, il }) => (<div key={tur} className="card">
          <h2 style={{ marginTop: 0 }}>{TUR_ADI[tur]}</h2>
          <p><span className={`badge ${bugun ? BADGE[bugun.status] || '' : ''}`}>{bugun ? DURUM[bugun.status] : 'Başlanmadı'}</span>{il && <span className="meta"> {il.tamam}/{il.toplam} tamam</span>}</p>
          <div className="inline">
            {bugun
              ? <button type="button" className="btn" onClick={() => onAc(tur, bugun.id)}>{bugun.status === 'acik' || bugun.status === 'geri' ? 'Devam et' : 'Görüntüle'}</button>
              : <button type="button" className="btn" onClick={() => onAc(tur)}>Yeni kontrol</button>}
            {bugun && yeni && <button type="button" className="btn ghost sm" onClick={() => onAc(tur)}>Yeni kontrol</button>}
            <button type="button" className="btn ghost sm" onClick={() => onAc(tur)}>Geçmiş</button>
          </div>
          {eskiAcik > 0 && <p className="notice is-warn">{eskiAcik} eski açık kontrol var. <button type="button" className="btn ghost sm" onClick={() => onAc(tur)}>Göster</button></p>}
        </div>))}
      </div>)}
  </>);
}
