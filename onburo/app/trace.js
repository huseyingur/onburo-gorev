'use client';
/* Trace / Takip (v73): departmanın takip edeceği işler. Kişiye atanmaz, bitiş saati yoktur; takip bitince kapatılır.
   Departman tasks.audience alanında tek değerdir; görünürlük veritabanında da uygulanır. */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, opDayStr, zonedIso, teamOf, fmtDT } from '../lib/util';
import { nowShift } from './handover';
import { useLoad, Loaded, fetchAll } from './data';
import { Modal, Field, Msg, DateInput, TimeInput, Segmented, Empty, toast, errText } from './ui';

const DEPTS = { resepsiyon: 'Resepsiyon', rezidans: 'Rezidans', bellboy_buggy: 'Bell & Buggy' };
let lastDept = 'resepsiyon';

export function TraceSection({ c }) {
  const cat = c.catList.find(k => k.name === 'Trace');
  const [picked, setPicked] = useState(lastDept);
  const [adding, setAdding] = useState(false);
  const dept = c.isMgr ? picked : teamOf(c.me.user_group) || 'resepsiyon';
  const s = useLoad(async () => {
    if (!cat) return [];
    const since = zonedIso(opDayStr(), '08:00');
    return fetchAll(() => supabase.from('tasks').select('id,title,status,start_at,created_at,created_by,completed_by,completed_at')
      .eq('category_id', cat.id).contains('audience', [dept]).or(`status.eq.open,and(status.eq.done,completed_at.gte.${since})`));
  }, c.ver, [cat?.id, dept]);
  if (!cat) return null; // v73 henüz çalıştırılmadı
  const when = t => t.start_at || t.created_at;
  const sorted = [...s.data].sort((a, b) => new Date(when(a)) - new Date(when(b)));
  const open = sorted.filter(t => t.status === 'open'); const done = sorted.filter(t => t.status === 'done');
  const setStatus = async (t, status) => {
    const { data, error } = await supabase.from('tasks').update({ status }).eq('id', t.id).select('id');
    if (error || !data?.length) { toast(error ? errText(error) : 'Bu kaydı değiştirme yetkiniz yok.', { error: true }); return; }
    toast(status === 'done' ? 'Takip kapatıldı.' : 'Takip yeniden açıldı.'); c.bump();
  };
  const row = t => (
    <article className="card" key={t.id}>
      <div className="pre">{t.title}</div>
      <div className="inline between">
        <span className="meta">{t.start_at && <><b>Başlangıç {fmtDT(t.start_at)}</b> · </>}{c.names[t.created_by] || '—'}{t.status === 'done' && ` · Kapatan: ${c.names[t.completed_by] || '—'}`}</span>
        {!c.preview && (t.status === 'open'
          ? <button type="button" className="btn ghost sm" onClick={() => setStatus(t, 'done')}>Kapat</button>
          : t.completed_by === c.me.id && <button type="button" className="btn quiet sm" onClick={() => setStatus(t, 'open')}>Geri al</button>)}
      </div>
    </article>
  );
  return (<section>
    <h2>Trace / Takip</h2>
    {c.isMgr && <div className="toolbar"><Segmented label="Departman" value={dept} onChange={d => { lastDept = d; setPicked(d); }} options={Object.entries(DEPTS)} /></div>}
    <Loaded s={s} rows={2}>
      {!open.length && <Empty title="Açık takip yok" />}
      {open.map(row)}
      {done.length > 0 && <details className="aside-card"><summary><b>Bugün kapatılanlar ({done.length})</b></summary>{done.map(row)}</details>}
    </Loaded>
    {!c.preview && <button type="button" className="btn ghost" onClick={() => setAdding(true)}>Takip ekle</button>}
    {adding && <TraceForm c={c} cat={cat} dept={dept} onClose={() => setAdding(false)} />}
  </section>);
}

function TraceForm({ c, cat, dept, onClose }) {
  const [f, setF] = useState({ text: '', day: todayStr(), time: '' });
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const set = (k, v) => setF(x => ({ ...x, [k]: v }));
  const save = async e => {
    e.preventDefault(); setMsg('');
    if (!f.text.trim()) { setMsg('Açıklama yazın.'); return; }
    setBusy(true);
    const { error } = await supabase.from('tasks').insert({ title: f.text.trim(), category_id: cat.id, audience: [dept], shift: nowShift(),
      due_date: f.day, start_at: f.time ? zonedIso(f.day, f.time) : null });
    setBusy(false);
    if (error) { setMsg('Kaydedilemedi: ' + errText(error)); return; }
    toast('Takip eklendi.'); c.bump(); onClose();
  };
  return (
    <Modal title={`Takip ekle (${DEPTS[dept]})`} onClose={onClose}>
      <form onSubmit={save}>
        <Field label="Açıklama" required><textarea autoFocus value={f.text} maxLength={2000} onChange={e => set('text', e.target.value)} /></Field>
        <Field label="Başlangıç tarihi"><DateInput value={f.day} onChange={e => set('day', e.target.value || todayStr())} /></Field>
        <Field label="Başlangıç saati" optional><TimeInput value={f.time} onChange={e => set('time', e.target.value)} /></Field>
        <Msg>{msg}</Msg>
        <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button></div>
      </form>
    </Modal>
  );
}
