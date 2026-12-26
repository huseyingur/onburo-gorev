'use client';
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { TZ, fmtDT, teamOf } from '../lib/util';
import { Field, Msg, Loading, LoadError, Empty, Segmented, toast, ask, errText } from './ui';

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

/* Görevlerim yanında: açık vardiya notları. Yönetim her departmanı ayrı kartta görür */
export function HandoverBanner({ c, open }) {
  const depts = !c.can('devir', 'view') ? [] : c.isMgr ? Object.keys(DEPTS) : [myDept(c)];
  return depts.map(d => <DeptBanner key={d} c={c} dept={d} open={open} />);
}

function DeptBanner({ c, dept, open: startOpen }) {
  const [notes, , err] = useNotes(c, dept, true, 20);
  const [open] = useState(startOpen);
  if (err && !notes) return <div className="notice is-warn" role="alert">{DEPTS[dept]} vardiya notları yüklenemedi.</div>;
  if (!notes?.length) return null;
  return (
    <details className="aside-card" open={open}>
      <summary><b>{DEPTS[dept]} vardiya notları ({notes.length})</b><span className="preview">{notes[0].body}</span></summary>
      {notes.map(n => (
        <div key={n.id} className="hn"><div className="meta">{SHIFT[n.from_shift]} · {c.names[n.created_by] || '—'} · {fmtDT(n.created_at)}</div><div className="pre">{n.body}</div></div>
      ))}
      <a className="more" href="#handover" onClick={() => { lastDept = dept; }}>Tümünü gör</a>
    </details>
  );
}

/* Vardiya notları sekmesi: personel yalnızca kendi departmanını, yönetim departmanları ayrı sekmelerde görür */
export function HandoverScreen({ c }) {
  const [picked, setPicked] = useState(lastDept);
  const [drafts, setDrafts] = useState({}); // yazılmakta olan not departmana bağlıdır; sekme değişince karışmaz
  const dept = c.isMgr ? picked : myDept(c);
  return (<>
    {c.isMgr
      ? <div className="toolbar"><Segmented label="Departman" value={dept} onChange={d => { lastDept = d; setPicked(d); }} options={Object.entries(DEPTS)} /></div>
      : <h2>{DEPTS[dept]}</h2>}
    <DeptNotes key={dept} c={c} dept={dept} body={drafts[dept] || ''} setBody={v => setDrafts(x => ({ ...x, [dept]: v }))} />
  </>);
}

function DeptNotes({ c, dept, body, setBody, openOnly = false, limit = 100, compact = false }) {
  const [notes, setNotes, loadErr, retry] = useNotes(c, dept, openOnly, limit);
  const [shift, setShift] = useState(nowShift());
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const [writing, setWriting] = useState(!!body); // ana sayfada form "Not ekle" ile açılır

  const add = async e => {
    e.preventDefault(); setMsg('');
    if (!body.trim()) { setMsg('Not yazın.'); return; }
    setBusy(true);
    const { data, error } = await supabase.from('handover_notes').insert({ department: dept, from_shift: shift, body: body.trim() }).select().single();
    setBusy(false);
    if (error) { setMsg('Kaydedilemedi: ' + errText(error)); return; }
    setNotes([data, ...(notes || [])]); setBody(''); toast('Vardiya notu eklendi.');
  };
  const close = async n => {
    const { error } = await supabase.rpc('devir_notu_kapat', { p_id: n.id });
    if (error) toast('Kapatılamadı: ' + errText(error), { error: true }); else { toast('Not kapatıldı.'); c.bump(); }
  };
  const del = async n => {
    if (!(await ask({ title: 'Not silinsin mi?', body: n.body.length > 120 ? n.body.slice(0, 120) + '…' : n.body, confirm: 'Notu sil', danger: true }))) return;
    const { data, error } = await supabase.from('handover_notes').delete().eq('id', n.id).select('id');
    if (error || !data?.length) toast('Silinemedi: ' + (error ? errText(error) : 'bu notu silme yetkiniz yok.'), { error: true }); else { setNotes(notes.filter(x => x.id !== n.id)); toast('Not silindi.'); }
  };

  const form = c.can('devir', 'add') && (compact && !writing
    ? <button type="button" className="btn ghost" onClick={() => setWriting(true)}>Not ekle</button>
    : <form className="card" onSubmit={add}>
      <Field label={`Vardiya notu (${DEPTS[dept]})`} hint="Yarım kalan işler, misafir istekleri, arızalar…">
        <textarea autoFocus={compact} value={body} onChange={e => setBody(e.target.value)} maxLength={2000} placeholder="Vardiyada bilinmesi gerekenler" />
      </Field>
      <Msg>{msg}</Msg>
      <div className="actions">
        <label className="inline meta">Vardiya
          <select value={shift} onChange={e => setShift(e.target.value)}>{Object.entries(SHIFT).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select>
        </label>
        <button className="btn push" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Not ekle'}</button>
      </div>
    </form>);

  return (<>
    {!compact && form}
    {!notes && !loadErr && <Loading rows={2} />}
    {loadErr && <LoadError error={loadErr} onRetry={retry} />}
    {notes && !notes.length && <Empty title="Henüz vardiya notu yok">{compact ? 'İlk notu aşağıdan ekleyebilirsiniz.' : 'İlk notu yukarıdan ekleyebilirsiniz.'}</Empty>}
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
    {compact && form}
  </>);
}

/* Bugün ekranının alt kısmı: açık vardiya notları ve not yazma (v74) */
export function HomeNotes({ c }) {
  const [picked, setPicked] = useState(lastDept);
  const [body, setBody] = useState('');
  const dept = c.isMgr ? picked : myDept(c);
  if (!c.can('devir', 'view')) return null;
  return (<section>
    <h2>Vardiya notları</h2>
    {c.isMgr && <div className="toolbar"><Segmented label="Departman" value={dept} onChange={d => { lastDept = d; setPicked(d); setBody(''); }} options={Object.entries(DEPTS)} /></div>}
    <DeptNotes key={dept} c={c} dept={dept} body={body} setBody={setBody} openOnly limit={20} compact />
    <p><a href="#handover">Tüm notlar</a></p>
  </section>);
}
