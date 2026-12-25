'use client';
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { TZ, fmtDT, teamOf } from '../lib/util';
import { Loading, LoadError, Empty, Segmented, toast, ask, errText } from './ui';

const SHIFT = { A: 'A Vardiyası', B: 'B Vardiyası', C: 'C Vardiyası' };
// Departmanlar: anahtarlar lib/util.js içindeki TEAMS ve veritabanındaki my_team() ile aynıdır
const DEPTS = { resepsiyon: 'Resepsiyon', rezidans: 'Rezidans', bellboy_buggy: 'Bell & Buggy' };
const myDept = c => teamOf(c.me.user_group) || 'resepsiyon';
let lastDept = 'resepsiyon'; // yönetimin son baktığı departman (sayfa değişince korunur)
// Kıbrıs saatine göre şu anki vardiya: 08–16 A, 16–24 B, 00–08 C
export const nowShift = () => {
  const h = Number(new Date().toLocaleTimeString('en-GB', { timeZone: TZ, hour: '2-digit', hour12: false }).slice(0, 2));
  return h >= 16 ? 'B' : h >= 8 ? 'A' : 'C';
};

function useNotes(c, dept, openOnly, limit) {
  const [notes, setNotes] = useState(null); const [err, setErr] = useState(null); const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    let q = supabase.from('handover_notes').select('*').eq('department', dept).order('created_at', { ascending: false }).limit(limit);
    if (openOnly) q = q.is('closed_at', null);
    q.then(({ data, error }) => { if (!live) return; setErr(error); if (!error) setNotes(data || []); });
    return () => { live = false; };
  }, [c.ver, dept, openOnly, limit, attempt]);
  return [notes, setNotes, err, () => { setErr(null); setAttempt(a => a + 1); }];
}

/* Görevlerim yanında: açık devir notları. Yönetim her departmanı ayrı kartta görür */
export function HandoverBanner({ c, open }) {
  const depts = !c.can('devir', 'view') ? [] : c.isMgr ? Object.keys(DEPTS) : [myDept(c)];
  return depts.map(d => <DeptBanner key={d} c={c} dept={d} open={open} />);
}

function DeptBanner({ c, dept, open: startOpen }) {
  const [notes, , err] = useNotes(c, dept, true, 20);
  const [open] = useState(startOpen);
  if (err && !notes) return <div className="notice is-warn" role="alert">{DEPTS[dept]} devir kayıtları yüklenemedi.</div>;
  if (!notes?.length) return null;
  return (
    <details className="aside-card" open={open}>
      <summary><b>{DEPTS[dept]} devir ({notes.length})</b><span className="preview">{notes[0].body}</span></summary>
      {notes.map(n => (
        <div key={n.id} className="hn"><div className="meta">{SHIFT[n.from_shift]} · {c.names[n.created_by] || '—'} · {fmtDT(n.created_at)}</div><div className="pre">{n.body}</div></div>
      ))}
      <a className="more" href="#handover" onClick={() => { lastDept = dept; }}>Tümünü gör</a>
    </details>
  );
}

/* Devir notları sekmesi: personel yalnızca kendi departmanını, yönetim departmanları ayrı sekmelerde görür.
   v73: not yalnızca Vardiyayı Kapat ekranında yazılır; burada okunur, kapatılır, silinir. */
export function HandoverScreen({ c }) {
  const [picked, setPicked] = useState(lastDept);
  const dept = c.isMgr ? picked : myDept(c);
  return (<>
    {c.isMgr
      ? <div className="toolbar"><Segmented label="Departman" value={dept} onChange={d => { lastDept = d; setPicked(d); }} options={Object.entries(DEPTS)} /></div>
      : <h2>{DEPTS[dept]}</h2>}
    <DeptNotes key={dept} c={c} dept={dept} />
  </>);
}

function DeptNotes({ c, dept }) {
  const [notes, setNotes, loadErr, retry] = useNotes(c, dept, false, 100);

  const close = async n => {
    const { error } = await supabase.rpc('devir_notu_kapat', { p_id: n.id });
    if (error) toast('Kapatılamadı: ' + errText(error), { error: true }); else { toast('Not kapatıldı.'); c.bump(); }
  };
  const del = async n => {
    if (!(await ask({ title: 'Not silinsin mi?', body: n.body.length > 120 ? n.body.slice(0, 120) + '…' : n.body, confirm: 'Notu sil', danger: true }))) return;
    const { data, error } = await supabase.from('handover_notes').delete().eq('id', n.id).select('id');
    if (error || !data?.length) toast('Silinemedi: ' + (error ? errText(error) : 'bu notu silme yetkiniz yok.'), { error: true }); else { setNotes(notes.filter(x => x.id !== n.id)); toast('Not silindi.'); }
  };

  return (<>
    {!notes && !loadErr && <Loading rows={2} />}
    {loadErr && <LoadError error={loadErr} onRetry={retry} />}
    {notes && !notes.length && <Empty title="Henüz devir notu yok">Notlar Vardiyayı Kapat ekranında yazılır.</Empty>}
    {(notes || []).map(n => (
      <article className="card" key={n.id}>
        <div className="inline between">
          <span className="meta"><b>{SHIFT[n.from_shift]}</b> · {c.names[n.created_by] || '—'} · {fmtDT(n.created_at)}</span>
          {n.closed_at ? <span className="badge is-ok">Kapandı · {c.names[n.closed_by] || 'eski not'}</span>
            : c.can('devir', 'add') && <button type="button" className="btn ghost sm" onClick={() => close(n)}>Kapat</button>}
          {(c.isMgr || n.created_by === c.me.id) && c.can('devir', 'delete') && <button type="button" className="btn quiet sm" aria-label={`Notu sil: ${fmtDT(n.created_at)}`} onClick={() => del(n)}>Sil</button>}
        </div>
        <div className="pre">{n.body}</div>
      </article>
    ))}
  </>);
}
