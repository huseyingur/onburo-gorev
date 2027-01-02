'use client';
/* Ana sayfa (Bugün): günün operasyon özeti ve hızlı görev ekleme */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, opDayStr, addDays, monday, zonedIso, SHIFT_END, canTake, deptOf, TEAMS } from '../lib/util';
import { dayStats } from '../lib/hotelstats';
import { useWeek } from './ops';
import { nowShift } from './handover';
import { SHIFTS, nameOf } from './common';
import { assignNew, assignedText } from './assign';
import { Modal, Field, Msg, DateInput, Loading, toast, errText } from './ui';

export function DaySummary({ c }) {
  const date = todayStr();
  const [d, retry] = useWeek(monday(date), c.ver);
  let body;
  if (d.loading) body = <Loading rows={3} />;
  else if (d.error) body = <p className="meta">Alınamadı. <button type="button" className="btn ghost sm" onClick={retry}>Tekrar dene</button></p>;
  else {
    const events = d.events.filter(e => e.event_date === date);
    const s = d.rows.length ? dayStats(d.rows, date, events.length, d.rules, d.groupDefs) : null;
    const rows = s ? [['Doluluk', `%${s.occupancy}`], ['Giriş', s.arrivals.rooms], ['Çıkış', s.departures.rooms], ['VIP', s.vip.rooms], ['Balayı', s.honeymoon.rooms], ['Yoğunluk', `${s.score} · ${s.level}`]] : [];
    const dutyMgr = d.duty.find(x => x.duty_date === date);
    rows.push(['Nöbetçi müdür', dutyMgr
      ? <>{dutyMgr.full_name}{dutyMgr.phone && <> · <a href={`tel:${dutyMgr.phone.replace(/\s/g, '')}`}>{dutyMgr.phone}</a></>}</>
      : '—']);
    body = (<>
      {!s && <p className="meta">Bu hafta için rezervasyon listesi yok.</p>}
      <dl>{rows.map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}</dl>
      {s?.groups.map(g => <div key={g.key} className="hn"><b>{g.name}</b> <span className="meta">{g.status} · {g.rooms} oda</span></div>)}
      {events.map(e => <div key={e.id} className="hn"><b>{e.venue}</b> {e.start_time?.slice(0, 5)} {e.title}</div>)}
    </>);
  }
  return <section className="card"><h2>Günün özeti</h2>{body}<a href="#ops">Haftalık Operasyon</a></section>;
}

export function QuickTask({ c, onClose }) {
  const [f, setF] = useState({ title: '', desc: '', who: '', shift: nowShift(), day: opDayStr(), dept: '' });
  const own = deptOf(c.me.user_group); // personelin görevi kendi departmanına gider; yönetim seçer
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const set = (k, v) => setF(x => ({ ...x, [k]: v }));
  const save = async ev => {
    ev.preventDefault(); setMsg('');
    if (!f.title.trim()) { setMsg('Başlık yazın.'); return; }
    const cats = c.catList.filter(k => !k.mgr_only && k.name !== 'Trace');
    const cat = cats.find(k => k.name === 'Operasyon') || cats[0];
    if (!cat) { setMsg('Kategori bulunamadı.'); return; }
    if (f.day < opDayStr()) { setMsg('Tarih bugünden önce olamaz.'); return; }
    const due_at = zonedIso(f.shift === 'C' ? addDays(f.day, 1) : f.day, SHIFT_END[f.shift]);
    setBusy(true);
    const dept = own || f.dept; const id = crypto.randomUUID(); // kimlik burada üretilir: kaydı geri okuma yetkisi gerekmez
    const { error } = await supabase.from('tasks').insert({ id, audience: dept ? [dept] : null, title: f.title.trim(), description: f.desc.trim() || null, category_id: cat.id, shift: f.shift, assignee: f.who || null, due_date: f.day, due_at });
    if (error) { setBusy(false); setMsg('Kaydedilemedi: ' + errText(error)); return; }
    const who = f.who || await assignNew(id);
    setBusy(false);
    toast('Görev eklendi.' + assignedText(c.names, who)); c.bump(); onClose();
  };
  return (
    <Modal title="Görev ekle" onClose={onClose}>
      <form onSubmit={save}>
        <Field label="Başlık" required><input value={f.title} maxLength={200} onChange={e => set('title', e.target.value)} /></Field>
        <Field label="Açıklama" optional><textarea value={f.desc} onChange={e => set('desc', e.target.value)} /></Field>
        {own
          ? <p className="hint">Görev {TEAMS[own].label} için açılır.</p>
          : <Field label="Departman"><select value={f.dept} onChange={e => set('dept', e.target.value)}><option value="">Tümü</option>{Object.entries(TEAMS).map(([k, t]) => <option key={k} value={k}>{t.label}</option>)}</select></Field>}
        <Field label="Kime" optional hint="Boş bırakırsanız vardiya planına göre atanır."><select value={f.who} onChange={e => set('who', e.target.value)}><option value="">Otomatik</option>{c.people.filter(p => p.active && canTake(p, null)).map(p => <option key={p.id} value={p.id}>{nameOf(p)}</option>)}</select></Field>
        <Field label="Vardiya"><select value={f.shift} onChange={e => set('shift', e.target.value)}>{Object.keys(SHIFTS).map(k => <option key={k} value={k}>{k}</option>)}</select></Field>
        <Field label="Tarih"><DateInput min={opDayStr()} value={f.day} onChange={e => set('day', e.target.value || opDayStr())} /></Field>
        <Msg>{msg}</Msg>
        <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button></div>
      </form>
    </Modal>
  );
}
