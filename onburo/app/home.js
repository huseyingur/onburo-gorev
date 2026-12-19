'use client';
/* Ana sayfa (Bugün): günün operasyon özeti ve hızlı görev ekleme */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, opDayStr, addDays, monday, zonedIso, SHIFT_END, canTake } from '../lib/util';
import { dayStats } from '../lib/hotelstats';
import { useWeek } from './ops';
import { nowShift } from './handover';
import { SHIFTS, nameOf } from './common';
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
    rows.push(['Nöbetçi müdür', d.duty.find(x => x.duty_date === date)?.full_name || '—']);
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
  const [f, setF] = useState({ title: '', desc: '', who: '', guest: false, shift: nowShift(), day: opDayStr() });
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const set = (k, v) => setF(x => ({ ...x, [k]: v }));
  const save = async ev => {
    ev.preventDefault(); setMsg('');
    if (!f.title.trim()) { setMsg('Başlık yazın.'); return; }
    const cats = c.catList.filter(k => !k.mgr_only);
    const cat = f.guest ? cats.find(k => k.name === 'Misafir&Takip') : cats.find(k => k.name === 'Operasyon') || cats.find(k => k.name !== 'Misafir&Takip');
    if (!cat) { setMsg('Kategori bulunamadı.'); return; }
    if (f.day < opDayStr()) { setMsg('Tarih bugünden önce olamaz.'); return; }
    // Misafir talebi atanmaz; seçilen günün sonuna kadar her vardiyada görünür
    const day = f.guest ? opDayStr() : f.day;
    const due_at = f.guest ? zonedIso(f.day, '23:59') : zonedIso(f.shift === 'C' ? addDays(f.day, 1) : f.day, SHIFT_END[f.shift]);
    setBusy(true);
    const { error } = await supabase.from('tasks').insert({ title: f.title.trim(), description: f.desc.trim() || null, category_id: cat.id, shift: f.guest ? nowShift() : f.shift, assignee: f.guest ? null : f.who || null, due_date: day, due_at });
    setBusy(false);
    if (error) { setMsg('Kaydedilemedi: ' + errText(error)); return; }
    toast('Görev eklendi.'); c.bump(); onClose();
  };
  return (
    <Modal title="Görev ekle" onClose={onClose}>
      <form onSubmit={save}>
        <label className="pill"><input type="checkbox" checked={f.guest} onChange={e => set('guest', e.target.checked)} />Misafir talebi</label>
        <Field label="Başlık" required><input value={f.title} maxLength={200} onChange={e => set('title', e.target.value)} /></Field>
        <Field label="Açıklama" optional><textarea value={f.desc} onChange={e => set('desc', e.target.value)} /></Field>
        {!f.guest && <Field label="Kime" optional><select value={f.who} onChange={e => set('who', e.target.value)}><option value="">Atanmamış</option>{c.people.filter(p => p.active && canTake(p, null)).map(p => <option key={p.id} value={p.id}>{nameOf(p)}</option>)}</select></Field>}
        {!f.guest && <Field label="Vardiya"><select value={f.shift} onChange={e => set('shift', e.target.value)}>{Object.keys(SHIFTS).map(k => <option key={k} value={k}>{k}</option>)}</select></Field>}
        <Field label={f.guest ? 'Takip bitiş tarihi' : 'Tarih'}><DateInput min={opDayStr()} value={f.day} onChange={e => set('day', e.target.value || opDayStr())} /></Field>
        <Msg>{msg}</Msg>
        <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button></div>
      </form>
    </Modal>
  );
}
