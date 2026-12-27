'use client';
/* Vardiya Özeti (v74): kapatılan vardiyada kontrolleri kim yaptı, görevleri kim tamamladı, raporları kim onayladı */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { fmtD } from '../lib/util';
import { ozetReport } from '../lib/ozet/report';
import { useLoad, Loaded } from './data';
import { SHIFT_NAME } from './common';
import { savePdf } from './pdfsave';
import { CashPhoto } from './devir';
import { Empty } from './ui';

export function OzetScreen({ c }) {
  const [picked, setPicked] = useState('');
  const list = useLoad(async () => {
    const { data, error } = await supabase.rpc('vardiya_ozetleri', { p_gun: 30 });
    if (error) throw error;
    return data;
  }, c.ver, []);
  const id = list.data.some(r => r.id === picked) ? picked : list.data[0]?.id || '';
  const one = useLoad(async () => {
    if (!id) return null;
    const { data, error } = await supabase.rpc('vardiya_ozeti', { p_id: id });
    if (error) throw error;
    return data;
  }, c.ver, [id], null);
  const model = one.data ? ozetReport(one.data) : null;
  return (
    <Loaded s={list}>
      {!list.data.length && <Empty title="Kapatılmış vardiya yok">Özet, vardiya kapatılınca oluşur.</Empty>}
      {list.data.length > 0 && (<>
        <div className="toolbar">
          <label className="inline meta">Vardiya
            <select value={id} onChange={e => setPicked(e.target.value)}>{list.data.map(r => <option key={r.id} value={r.id}>{fmtD(r.duty_date)} · {SHIFT_NAME(r.shift)} · {r.giver}</option>)}</select>
          </label>
          {model && <button type="button" className="btn ghost" onClick={() => savePdf(model)}>PDF indir</button>}
        </div>
        <Loaded s={one}>
          {model && (<>
            <div className="card">
              <p><b>{model.status}</b></p>
              {model.meta.map(([k, v]) => <p key={k} className="meta">{k}: {v}</p>)}
              <p className="meta">{model.summary.map(([k, v]) => `${k}: ${v}`).join(' · ')}</p>
              <CashPhoto path={one.data.kapanis.cash_path} />
            </div>
            {model.sections.map(s => (
              <div className="card" key={s.title}>
                <h2 style={{ marginTop: 0 }}>{s.title}</h2>
                {!s.rows.length ? <p className="meta">{s.empty}</p> : (
                  <table className="rtable"><thead><tr>{s.head.map(h => <th key={h}>{h}</th>)}</tr></thead><tbody>
                    {s.rows.map((r, i) => <tr key={i}>{r.map((v, n) => <td key={n} data-label={s.head[n]} className="pre">{v}</td>)}</tr>)}
                  </tbody></table>)}
              </div>
            ))}
          </>)}
        </Loaded>
      </>)}
    </Loaded>
  );
}
