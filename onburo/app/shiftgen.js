'use client';
import { Fragment, useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { addDays, fmtD, monday, todayStr } from '../lib/util';
import { DEFAULTS, TEAMS, teamOf, generate, check } from '../lib/shiftgen';
import { fetchAll } from './data';
import { Loading, Modal, toast, ask, errText } from './ui';

const CODES = ['', 'A', 'B', 'C', 'D', 'E', 'F', 'M', 'D-B', 'B-M', 'OFF', 'Y.I', 'A.I', 'U.I', 'R.I', 'CITY'];
const DAYS = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
const BLOCKS = [['', 'Blok seç'], ['A', 'A Blok'], ['B', 'B Blok'], ['C', 'C Blok']];
// Renk körlüğüne uygun (Okabe-Ito) palet + desen: renk tek başına ayırt edici değil
const HEX = { Resepsiyon: '#56B4E9', Santral: '#009E73', Bell: '#D55E00', Buggy: '#A6761D', A: '#0072B2', B: '#E69F00', C: '#CC79A7', izin: '#F0E442', OFF: '#6B7280' };
const PAT = {
  B: 'repeating-linear-gradient(45deg, rgba(0,0,0,.3) 0 3px, transparent 3px 8px)',
  C: 'radial-gradient(rgba(0,0,0,.4) 1.5px, transparent 2px) 0 0/8px 8px',
  OFF: 'repeating-linear-gradient(-45deg, rgba(0,0,0,.35) 0 3px, transparent 3px 7px)'
};
const tint = (k, a = '77') => (HEX[k] ? [PAT[k], `linear-gradient(${HEX[k]}${a}, ${HEX[k]}${a})`, 'var(--surface)'].filter(Boolean).join(', ') : 'var(--surface)');
const colorOf = (cell, team) => {
  const v = cell?.v;
  if (!v) return null;
  if (v === 'OFF') return 'OFF';
  if (!/^[A-FM](-[A-FM])?$/.test(v)) return 'izin';
  return team === 'Rezidans' ? cell.block || null : team;
};
const label = c => c || '-';
const mini = { padding: '3px 6px', textAlign: 'center', verticalAlign: 'middle' };
const sticky = { position: 'sticky', left: 0, background: 'var(--surface)', minWidth: 150 };

export function ShiftGen({ ws: shown, onClose, onPublished }) {
  const next = addDays(monday(todayStr()), 7);
  const [ws, setWs] = useState(shown > monday(todayStr()) ? shown : next);
  const [dirty, setDirty] = useState(false);
  const [preview, setPreview] = useState(null);
  const [d, setD] = useState(null);
  const [cfg, setCfg] = useState(DEFAULTS);
  const [grid, setGrid] = useState(null);
  const [busy, setBusy] = useState(false);
  const days = [...Array(7)].map((_, i) => addDays(ws, i));

  useEffect(() => {
    let live = true;
    setD(null); setGrid(null); setDirty(false);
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
  const cell = (id, day, patch) => setDirty(true) || setGrid(g => ({ ...g, [id]: { ...g[id], [day]: { ...g[id]?.[day], ...patch } } }));
  const num = (k, label) => <label>{label} <input type="number" min="0" style={{ width: 70 }} value={cfg[k]} onChange={e => setCfg({ ...cfg, [k]: +e.target.value })} /></label>;
  const sel = (value, onChange, opts, style) => <select style={style} value={value || ''} onChange={e => onChange(e.target.value)}>{opts.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>;

  async function save(publish) {
    if (publish && !await ask({ title: 'Planı yayınla', body: `${fmtD(ws)} – ${fmtD(days[6])} haftasının mevcut planı bu taslakla değiştirilecek.`, confirm: 'Yayınla', cancel: 'Vazgeç' })) return;
    setBusy(true);
    let { error } = await supabase.from('shift_gen_settings').upsert({ id: 1, config: cfg });
    if (!error && grid) ({ error } = await supabase.from('shift_drafts').upsert({ week_start: ws, grid }));
    if (!error && publish) ({ error } = await supabase.rpc('publish_shift_draft', { ws }));
    setBusy(false);
    if (error) return toast(errText(error));
    toast(publish ? 'Plan yayınlandı' : 'Kaydedildi');
    setDirty(false);
    if (publish) onPublished(ws);
  }

  const discard = async body => !dirty || await ask({ title: 'Kaydedilmemiş değişiklikler var', body, confirm: 'Devam et', cancel: 'Vazgeç', danger: true });
  const go = async w => { if (await discard('Hafta değişirse elle yaptığınız değişiklikler silinir.')) setWs(w); };
  const warnings = grid ? check({ ws, cfg, grid, ...d }) : [];
  return (<div className="card">
    <h2>Otomatik plan</h2>
    <p>
      <button type="button" className="btn ghost sm" aria-label="Önceki hafta" onClick={() => go(addDays(ws, -7))}>‹</button>{' '}
      <b>{fmtD(ws)} – {fmtD(days[6])}</b>{' '}
      <button type="button" className="btn ghost sm" aria-label="Sonraki hafta" onClick={() => go(addDays(ws, 7))}>›</button>{' '}
      {ws !== next && <button type="button" className="btn ghost sm" onClick={() => go(next)}>Gelecek hafta</button>}
    </p>
    {!Object.keys(d.stats).length && <p>Bu hafta için Weekly Setup verisi yok, yoğunluk hesaba katılmayacak.</p>}
    <details>
      <summary>Ayarlar</summary>
      <p><label><input type="checkbox" checked={cfg.restRule} onChange={e => setCfg({ ...cfg, restRule: e.target.checked })} /> B→A ve C→B geçişini engelle</label></p>
      <p>{num('maxDays', 'En fazla ardışık gün')} {num('busyAt', 'Yoğun gün (giriş + çıkış oda)')} {num('busyExtra', 'Ek kişi')} {num('nightCAt', 'C blok gece için dolu oda')}</p>
      <p>{Object.entries(cfg.min).map(([k, v]) => <label key={k} style={{ display: 'inline-block', margin: 4 }}>{k.split('|')[0]}{k.split('|')[1] && ` ${k.split('|')[1]} Blok`} · {k.split('|')[2]} vardiyası <input type="number" min="0" style={{ width: 55 }} value={v} onChange={e => setCfg({ ...cfg, min: { ...cfg.min, [k]: +e.target.value } })} /></label>)}</p>
      <div style={{ overflowX: 'auto' }}><table><thead><tr><th>Personel</th><th>Ekip / destek</th><th>Sabit vardiya</th><th>OFF günü</th><th>Blok</th></tr></thead>
        <tbody>{d.staff.map(s => { const p = cfg.people[s.id] || {}; return (<tr key={s.id}><td>{s.full_name}</td>
          <td>{sel(teamOf(s, cfg), v => person(s.id, 'team', v), TEAMS.map(t => [t, t]))}</td>
          <td>{sel(p.fixed, v => person(s.id, 'fixed', v), [['', 'Yok'], ['A', 'A'], ['B', 'B'], ...(/supervisor/i.test(s.title || '') ? [] : [['C', 'C']]), ['E', 'E']])}</td>
          <td>{sel(p.off, v => person(s.id, 'off', v), [['', 'Otomatik'], ...DAYS.map((x, i) => [String(i), x])])}</td>
          <td>{sel(p.block, v => person(s.id, 'block', v), BLOCKS)}</td></tr>); })}</tbody></table></div>
    </details>
    <p>
      <button type="button" className="btn" disabled={busy} onClick={() => setPreview(generate({ ws, cfg, ...d }))}>Taslak oluştur</button>{' '}
      <button type="button" className="btn ghost" disabled={busy} onClick={() => save(false)}>Kaydet</button>{' '}
      <button type="button" className="btn" disabled={busy || !grid} onClick={() => save(true)}>Yayınla</button>{' '}
      <button type="button" className="btn ghost" onClick={async () => { if (await discard('Kapatırsanız elle yaptığınız değişiklikler silinir.')) onClose(); }}>Kapat</button>
    </p>
    {warnings.length > 0 && <details open><summary>{warnings.length} uyarı</summary><ul>{warnings.map((w, i) => <li key={i}>{w}</li>)}</ul></details>}
    {grid && <>
      <h3 id="taslak-duzenle">Taslak plan · değiştirmek için hücreye tıklayın</h3>
      <p>{[['OFF', 'OFF'], ['izin', 'İzin'], ['A', 'Rezidans A Blok'], ['B', 'Rezidans B Blok'], ['C', 'Rezidans C Blok'], ['Resepsiyon', 'Resepsiyon'], ['Santral', 'Santral'], ['Bell', 'Bell'], ['Buggy', 'Buggy']].map(([k, l]) => <span key={k} style={{ background: tint(k), border: '1px solid var(--line2)', borderRadius: 6, padding: '2px 10px', margin: '0 6px 6px 0', display: 'inline-block', fontWeight: 600 }}>{l}</span>)}</p>
      <div style={{ overflowX: 'auto' }}><table><thead><tr><th style={sticky}>Personel</th>{days.map((x, i) => <th key={x}>{DAYS[i]} {x.slice(8)}</th>)}</tr></thead>
        <tbody>{TEAMS.map(team => {
          const members = d.staff.filter(s => grid[s.id] && teamOf(s, cfg) === team);
          const rez = team === 'Rezidans';
          return members.length > 0 && <Fragment key={team}>
            <tr><th colSpan={8} style={{ background: team === 'Rezidans' ? 'var(--surface2)' : tint(team, 'CC'), color: 'var(--ink)' }}>{team} ({members.length})</th></tr>
            {members.map(s => <tr key={s.id}>
              <td style={{ ...sticky, borderLeft: `6px solid ${HEX[team] || 'var(--line2)'}` }}>{s.full_name}</td>
              {days.map(day => { const x = grid[s.id][day], bg = tint(colorOf(x, team)); return (<td key={day} style={{ background: bg, minWidth: 112, padding: 6 }}>
                {sel(x?.v, v => cell(s.id, day, { v }), CODES.map(c => [c, label(c)]), { background: bg, fontWeight: 600 })}
                {rez && /^[A-FM]/.test(x?.v || '') && x.v !== 'A.I' && sel(x.block, v => cell(s.id, day, { block: v }), BLOCKS, { background: bg, marginTop: 4 })}
              </td>); })}
            </tr>)}
          </Fragment>;
        })}</tbody></table></div>
    </>}
    {preview && <Modal size="wide" title="Taslak önizleme" subtitle={`${fmtD(ws)} – ${fmtD(days[6])}`} onClose={() => setPreview(null)}>
      {(w => w.length > 0 && <details><summary>{w.length} uyarı</summary><ul>{w.map((x, i) => <li key={i}>{x}</li>)}</ul></details>)(check({ ws, cfg, grid: preview, ...d }))}
      <div style={{ overflowX: 'auto' }}><table style={{ fontSize: 13 }}><thead><tr><th style={mini}>Personel</th>{days.map((x, i) => <th key={x} style={mini}>{DAYS[i]} {x.slice(8)}</th>)}</tr></thead>
        <tbody>{TEAMS.map(team => {
          const members = d.staff.filter(s => preview[s.id] && teamOf(s, cfg) === team);
          return members.length > 0 && <Fragment key={team}>
            <tr><th colSpan={8} style={{ ...mini, textAlign: 'left', background: team === 'Rezidans' ? 'var(--surface2)' : tint(team, 'CC'), color: 'var(--ink)' }}>{team}</th></tr>
            {members.map(s => <tr key={s.id}><td style={{ ...mini, textAlign: 'left', whiteSpace: 'nowrap', borderLeft: `6px solid ${HEX[team] || 'var(--line2)'}` }}>{s.full_name}</td>
              {days.map(day => { const x = preview[s.id][day], rez = team === 'Rezidans'; return <td key={day} style={{ ...mini, background: tint(colorOf(x, team)) }}><b>{x?.v || '-'}</b>{rez && x?.block && <small> {x.block} Blok</small>}</td>; })}
            </tr>)}
          </Fragment>;
        })}</tbody></table></div>
      <p>
        <button type="button" className="btn" onClick={() => { setGrid(preview); setDirty(true); setPreview(null); toast('Taslak aşağıdaki tabloya aktarıldı. Hücrelerden düzenleyebilirsiniz.'); setTimeout(() => document.getElementById('taslak-duzenle')?.scrollIntoView({ behavior: 'smooth' }), 150); }}>Onayla</button>{' '}
        <button type="button" className="btn ghost" onClick={() => setPreview(null)}>Vazgeç</button>
      </p>
    </Modal>}
  </div>);
}
