'use client';
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { addDays, fmtD } from '../lib/util';
import { DEFAULTS, TEAMS, teamOf, generate, check } from '../lib/shiftgen';
import { fetchAll } from './data';
import { Loading, toast, ask, errText } from './ui';

const CODES = ['', 'A', 'B', 'C', 'D', 'E', 'F', 'M', 'D-B', 'B-M', 'OFF', 'Y.I', 'A.I', 'U.I', 'R.I', 'CITY'];
const DAYS = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];

export function ShiftGen({ ws, onClose, onPublished }) {
  const [d, setD] = useState(null);
  const [cfg, setCfg] = useState(DEFAULTS);
  const [grid, setGrid] = useState(null);
  const [busy, setBusy] = useState(false);
  const days = [...Array(7)].map((_, i) => addDays(ws, i));

  useEffect(() => {
    let live = true;
    setD(null); setGrid(null);
    (async () => {
      const q = await Promise.all([
        supabase.from('staff').select('*').eq('active', true).order('sort_order'),
        supabase.from('staff_plan').select('*').gte('plan_date', addDays(ws, -28)).lt('plan_date', ws).limit(1000),
        supabase.from('leave_requests').select('*').in('status', ['approved', 'pending']).lte('date_from', days[6]).gte('date_to', ws),
        supabase.from('shift_gen_settings').select('config').eq('id', 1).maybeSingle(),
        supabase.from('shift_drafts').select('grid').eq('week_start', ws).maybeSingle()
      ]);
      const error = q.find(x => x.error)?.error;
      if (error) { toast(errText(error)); onClose(); return; }
      let res = [];
      try { res = await fetchAll(() => supabase.from('hotel_reservations').select('id,arrival,departure,rooms').eq('week_start', ws)); }
      catch (e) { toast(errText(e)); }
      const [st, pl, lv, se, dr] = q.map(x => x.data);
      const history = {}, leave = {}, pending = {}, stats = {};
      for (const r of pl) (history[r.staff_id] ||= {})[r.plan_date] = r.absence_code || (r.end_code && r.end_code !== r.start_code ? `${r.start_code}-${r.end_code}` : r.start_code);
      for (const r of lv) {
        const s = st.find(x => x.profile_id === r.user_id);
        if (s) for (const day of days.filter(x => x >= r.date_from && x <= r.date_to)) ((r.status === 'approved' ? leave : pending)[s.id] ||= {})[day] = r.code;
      }
      const sum = f => res.filter(f).reduce((n, r) => n + (r.rooms || 0), 0);
      if (res.length) for (const day of days) stats[day] = { moves: sum(r => r.arrival === day) + sum(r => r.departure === day), occupied: sum(r => r.arrival <= day && r.departure > day) };
      if (!live) return;
      setCfg({ ...DEFAULTS, ...se?.config, min: { ...DEFAULTS.min, ...se?.config?.min } });
      setGrid(dr?.grid || null);
      setD({ staff: st, history, leave, pending, stats });
    })();
    return () => { live = false; };
  }, [ws]);

  if (!d) return <Loading />;
  const person = (id, k, v) => setCfg(c => ({ ...c, people: { ...c.people, [id]: { ...c.people[id], [k]: v } } }));
  const cell = (id, day, patch) => setGrid(g => ({ ...g, [id]: { ...g[id], [day]: { ...g[id]?.[day], ...patch } } }));
  const num = (k, label) => <label>{label} <input type="number" min="0" style={{ width: 70 }} value={cfg[k]} onChange={e => setCfg({ ...cfg, [k]: +e.target.value })} /></label>;
  const sel = (value, onChange, opts) => <select value={value || ''} onChange={e => onChange(e.target.value)}>{opts.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>;

  async function save(publish) {
    if (publish && !await ask(`${fmtD(ws)} haftasının planı bu taslakla değiştirilsin mi?`)) return;
    setBusy(true);
    let { error } = await supabase.from('shift_gen_settings').upsert({ id: 1, config: cfg });
    if (!error && grid) ({ error } = await supabase.from('shift_drafts').upsert({ week_start: ws, grid }));
    if (!error && publish) ({ error } = await supabase.rpc('publish_shift_draft', { ws }));
    setBusy(false);
    if (error) return toast(errText(error));
    toast(publish ? 'Plan yayınlandı' : 'Kaydedildi');
    if (publish) onPublished();
  }

  const warnings = grid ? check({ ws, cfg, grid, ...d }) : [];
  return (<div className="card">
    <h2>Otomatik plan · {fmtD(ws)}</h2>
    {!Object.keys(d.stats).length && <p>Bu hafta için Weekly Setup verisi yok, yoğunluk hesaba katılmayacak.</p>}
    <details>
      <summary>Ayarlar</summary>
      <p><label><input type="checkbox" checked={cfg.restRule} onChange={e => setCfg({ ...cfg, restRule: e.target.checked })} /> B→A ve C→B geçişini engelle</label></p>
      <p>{num('maxDays', 'En fazla ardışık gün')} {num('busyAt', 'Yoğun gün (giriş + çıkış oda)')} {num('busyExtra', 'Ek kişi')} {num('nightCAt', 'C blok gece için dolu oda')}</p>
      <p>{Object.entries(cfg.min).map(([k, v]) => <label key={k} style={{ display: 'inline-block', margin: 4 }}>{k.split('|').filter(Boolean).join(' ')} <input type="number" min="0" style={{ width: 55 }} value={v} onChange={e => setCfg({ ...cfg, min: { ...cfg.min, [k]: +e.target.value } })} /></label>)}</p>
      <div style={{ overflowX: 'auto' }}><table><thead><tr><th>Personel</th><th>Ekip / destek</th><th>Sabit vardiya</th><th>OFF günü</th><th>Blok</th></tr></thead>
        <tbody>{d.staff.map(s => { const p = cfg.people[s.id] || {}; return (<tr key={s.id}><td>{s.full_name}</td>
          <td>{sel(teamOf(s, cfg), v => person(s.id, 'team', v), TEAMS.map(t => [t, t]))}</td>
          <td>{sel(p.fixed, v => person(s.id, 'fixed', v), [['', 'Yok'], ['A', 'A'], ['B', 'B'], ['C', 'C']])}</td>
          <td>{sel(p.off, v => person(s.id, 'off', v), [['', 'Otomatik'], ...DAYS.map((x, i) => [String(i), x])])}</td>
          <td>{sel(p.block, v => person(s.id, 'block', v), [['', '-'], ['A', 'A'], ['B', 'B'], ['C', 'C']])}</td></tr>); })}</tbody></table></div>
    </details>
    <p>
      <button type="button" className="btn" disabled={busy} onClick={async () => { if (!grid || await ask('Elle yaptığınız değişiklikler silinsin mi?')) setGrid(generate({ ws, cfg, ...d })); }}>Taslak oluştur</button>{' '}
      <button type="button" className="btn ghost" disabled={busy} onClick={() => save(false)}>Kaydet</button>{' '}
      <button type="button" className="btn" disabled={busy || !grid} onClick={() => save(true)}>Yayınla</button>{' '}
      <button type="button" className="btn ghost" onClick={onClose}>Kapat</button>
    </p>
    {warnings.length > 0 && <details open><summary>{warnings.length} uyarı</summary><ul>{warnings.map((w, i) => <li key={i}>{w}</li>)}</ul></details>}
    {grid && <div style={{ overflowX: 'auto' }}><table><thead><tr><th>Personel</th>{days.map((x, i) => <th key={x}>{DAYS[i]} {x.slice(8)}</th>)}</tr></thead>
      <tbody>{d.staff.filter(s => grid[s.id]).sort((a, b) => TEAMS.indexOf(teamOf(a, cfg)) - TEAMS.indexOf(teamOf(b, cfg))).map(s => (<tr key={s.id}>
        <td>{s.full_name}<br /><small>{teamOf(s, cfg)}</small></td>
        {days.map(day => (<td key={day}>
          {sel(grid[s.id][day]?.v, v => cell(s.id, day, { v }), CODES.map(c => [c, c || '-']))}
          {teamOf(s, cfg) === 'Rezidans' && sel(grid[s.id][day]?.block, v => cell(s.id, day, { block: v }), [['', '-'], ['A', 'A'], ['B', 'B'], ['C', 'C']])}
        </td>))}</tr>))}</tbody></table></div>}
  </div>);
}
