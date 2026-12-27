'use client';
import { Fragment, useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { addDays, fmtD, monday, todayStr } from '../lib/util';
import { DEFAULTS, TEAMS, teamOf, generate, check, parseCode, gridFromPlan } from '../lib/shiftgen';
import { dayStats } from '../lib/hotelstats';
import { compareStaff, isFom } from '../lib/staffsort';
import { fetchAll } from './data';
import { Loading, Modal, toast, ask, errText } from './ui';
import { autoText } from './assign';

const CODES = ['', 'A', 'B', 'C', 'D', 'E', 'F', 'M', 'D-B', 'B-M', 'OFF', 'Y.I', 'A.I', 'U.I', 'R.I', 'CITY'];
const DAYS = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
const BLOCKS = [['', 'Blok seç'], ['A', 'A Blok'], ['B', 'B Blok'], ['C', 'C Blok']];
const COLORS = { OFF: 'rgba(220,38,38,.28)', izin: 'rgba(245,158,11,.30)', A: '#1E3A8A', B: '#F59E0B', C: '#0F766E' };
const SHIFT = { A: ['#BFDBFE', '#1E3A8A'], B: ['#FDBA74', '#7C2D12'], C: ['#475569', '#fff'], E: ['#BBF7D0', '#14532D'] };
const FG = { A: '#fff', B: '#1a1a1a', C: '#fff' };
const fgOf = (cell, rez) => (/^[A-FM](-[A-FM])?$/.test(cell?.v || '') ? (rez ? FG[cell.block] : SHIFT[cell.v[0]]?.[1]) : undefined);
const tint = c => (c ? `linear-gradient(${c}, ${c}), var(--surface)` : 'var(--surface)');
const colorOf = (cell, rez) => {
  const v = cell?.v;
  if (!v) return null;
  if (v === 'OFF') return COLORS.OFF;
  if (v && !/^[A-FM](-[A-FM])?$/.test(v)) return COLORS.izin;
  return rez ? COLORS[cell.block] || null : SHIFT[v[0]]?.[0] || null;
};
const label = c => c || '-';
const mini = { padding: '3px 6px', textAlign: 'center', verticalAlign: 'middle' };
const sticky = { position: 'sticky', left: 0, background: 'var(--surface)', minWidth: 150 };

const GROUPS = ['Yönetim', ...TEAMS];
const inGroup = (s, g, cfg) => (g === 'Yönetim' ? isFom(s) : !isFom(s) && teamOf(s, cfg) === g);
function StatRows({ days, stats, style }) {
  if (!days.some(x => stats[x]?.score != null)) return null;
  const c = { textAlign: 'center' };
  return (<>
    {[['arrivals', 'Giriş'], ['departures', 'Çıkış'], ['occupied', 'Gün sonu oda']].map(([k, l]) => <tr key={k}><th style={style}>{l}</th>{days.map(x => <td key={x} style={c}>{stats[x]?.[k]}</td>)}</tr>)}
    <tr><th style={style}>Yoğunluk</th>{days.map(x => <td key={x} style={c}><b>{stats[x]?.score}</b><br /><small>{stats[x]?.level}</small></td>)}</tr>
  </>);
}

export function ShiftGen({ ws: shown, onClose, onPublished, onDirty }) {
  const thisWeek = monday(todayStr());
  const next = addDays(thisWeek, 7);
  const [ws, setWs] = useState(shown >= thisWeek ? shown : next);
  const live = ws === thisWeek; // bu hafta: yayınlanmış plan düzenlenir (taslak değil)
  const [dirty, setDirty] = useState(false);
  const [preview, setPreview] = useState(null);
  const [ed, setEd] = useState(null); // elle kod girilen hücre: { key, text }
  const [d, setD] = useState(null);
  const [cfg, setCfg] = useState(DEFAULTS);
  const [grid, setGrid] = useState(null);
  const [busy, setBusy] = useState(false);
  const days = [...Array(7)].map((_, i) => addDays(ws, i));
  useEffect(() => { onDirty?.(dirty); }, [dirty]); // eslint-disable-line react-hooks/exhaustive-deps -- yalnızca dirty değişince bildirilir

  useEffect(() => {
    let live = true;
    setD(null); setGrid(null); setDirty(false); // eslint-disable-line react-hooks/set-state-in-effect -- hafta değişince ekran sıfırlanıp yeniden yüklenir
    (async () => {
      const q = await Promise.all([
        supabase.from('staff').select('*').eq('active', true).order('sort_order'),
        supabase.from('staff_plan').select('*').gte('plan_date', addDays(ws, -28)).lt('plan_date', ws).limit(1000),
        supabase.from('leave_requests').select('*').in('status', ['approved', 'pending']).lte('date_from', days[6]).gte('date_to', ws),
        supabase.from('shift_gen_settings').select('config').eq('id', 1).maybeSingle(),
        supabase.from('shift_drafts').select('grid').eq('week_start', ws).maybeSingle(),
        supabase.from('hotel_vip_rules').select('*'),
        supabase.from('hotel_events').select('*').gte('event_date', ws).lte('event_date', days[6]),
        supabase.from('staff_plan').select('*').gte('plan_date', ws).lte('plan_date', days[6]).limit(1000) // yayınlanmış plan
      ]);
      const error = q.find(x => x.error)?.error;
      if (error) { toast(errText(error)); onClose(); return; }
      let res = [];
      try { res = await fetchAll(() => supabase.from('hotel_reservations').select('id,arrival,departure,rooms').eq('week_start', ws)); }
      catch (e) { toast(errText(e)); }
      const [st, pl, lv, se, dr, , , wk] = q.map(x => x.data);
      const history = {}, leave = {}, pending = {}, stats = {};
      for (const r of pl) (history[r.staff_id] ||= {})[r.plan_date] = r.absence_code || (r.end_code && r.end_code !== r.start_code ? `${r.start_code}-${r.end_code}` : r.start_code);
      for (const r of lv) {
        const s = st.find(x => x.id === r.staff_id || (r.user_id && x.profile_id === r.user_id));
        if (s) for (const day of days.filter(x => x >= r.date_from && x <= r.date_to)) ((r.status === 'approved' ? leave : pending)[s.id] ||= {})[day] = r.code;
      }
      if (res.length) for (const day of days) {
        const x = dayStats(res, day, (q[6].data || []).filter(e => e.event_date === day).length, q[5].data || [], []);
        stats[day] = { moves: x.arrivals.rooms + x.departures.rooms, occupied: x.occupied.rooms, arrivals: x.arrivals.rooms, departures: x.departures.rooms, score: x.score, level: x.level };
      }
      if (!live) return;
      setCfg({ ...DEFAULTS, ...se?.config, min: { ...DEFAULTS.min, ...se?.config?.min } });
      // Bu hafta yayınlanmış plan esas alınır (eski bir taslak Excel yüklemesini ezmesin); sonraki haftalarda önce taslak
      const published = wk?.length ? Object.assign(gridFromPlan(wk), Object.fromEntries(st.filter(s => !wk.some(r => r.staff_id === s.id)).map(s => [s.id, {}]))) : null;
      setGrid((ws === thisWeek ? published || dr?.grid : dr?.grid || published) || null);
      setD({ staff: st, history, leave, pending, stats, hasPlan: !!wk?.length });
    })();
    return () => { live = false; };
  }, [ws]); // eslint-disable-line react-hooks/exhaustive-deps -- yalnızca hafta değişince yeniden yüklenir

  if (!d) return <Loading />;
  const person = (id, k, v) => setCfg(c => ({ ...c, people: { ...c.people, [id]: { ...c.people[id], [k]: v } } }));
  const cell = (id, day, patch) => setDirty(true) || setGrid(g => ({ ...g, [id]: { ...g[id], [day]: { ...g[id]?.[day], ...patch } } }));
  const num = (k, label) => <label>{label} <input type="number" min="0" style={{ width: 70 }} value={cfg[k]} onChange={e => setCfg({ ...cfg, [k]: +e.target.value })} /></label>;
  const sel = (value, onChange, opts, style) => <select style={style} value={value || ''} onChange={e => onChange(e.target.value)}>{opts.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>;

  async function save(publish) {
    if (publish && !await ask({ title: 'Planı yayınla ve görevleri yeniden ata', body: `${fmtD(ws)} – ${fmtD(days[6])} haftasının mevcut planı bu plan ile değiştirilecek. Görev atama sistemi açıksa görevler yeni plana göre yeniden atanır; elle atanan görevlere ve biten vardiyalara dokunulmaz.`, confirm: 'Yayınla ve yeniden ata', cancel: 'Vazgeç' })) return;
    setBusy(true);
    let res = null;
    let { error } = await supabase.from('shift_gen_settings').upsert({ id: 1, config: cfg });
    if (!error && grid) ({ error } = await supabase.from('shift_drafts').upsert({ week_start: ws, grid }));
    if (!error && publish) ({ data: res, error } = await supabase.rpc('publish_shift_draft', { ws }));
    setBusy(false);
    if (error) return toast(errText(error));
    toast(publish ? `Plan yayınlandı. ${autoText({ data: res })}`.trim() : 'Kaydedildi');
    setDirty(false);
    if (publish) onPublished(ws);
  }

  const discard = async body => !dirty || await ask({ title: 'Kaydedilmemiş değişiklikler var', body, confirm: 'Devam et', cancel: 'Vazgeç', danger: true });
  const go = async w => { if (await discard('Hafta değişirse elle yaptığınız değişiklikler silinir.')) setWs(w); };
  const warnings = grid ? check({ ws, cfg, grid, ...d }) : [];
  return (<div className="card">
    <h2>Plan oluştur</h2>
    <p>
      <button type="button" className="btn ghost sm" aria-label="Önceki hafta" disabled={ws <= thisWeek} onClick={() => go(addDays(ws, -7))}>‹</button>{' '}
      <b>{fmtD(ws)} – {fmtD(days[6])}</b>{' '}
      <button type="button" className="btn ghost sm" aria-label="Sonraki hafta" onClick={() => go(addDays(ws, 7))}>›</button>{' '}
      {ws !== thisWeek && <button type="button" className="btn ghost sm" onClick={() => go(thisWeek)}>Bu hafta</button>}{' '}
      {ws !== next && <button type="button" className="btn ghost sm" onClick={() => go(next)}>Gelecek hafta</button>}
    </p>
    {live && <p className="meta">Bu hafta yayınlanmış plan düzenlenir. Hücreyi değiştirip "Yayınla ve görevleri yeniden ata" deyin: görevler yeni plana göre yeniden atanır, biten vardiyalara ve elle atanan görevlere dokunulmaz.</p>}
    {!Object.keys(d.stats).length && <p>Bu hafta için Haftalık Operasyon Kurulum verisi yok, yoğunluk hesaba katılmayacak.</p>}
    <details>
      <summary>Ayarlar</summary>
      <p><label><input type="checkbox" checked={cfg.restRule} onChange={e => setCfg({ ...cfg, restRule: e.target.checked })} /> B→A ve C→B geçişini engelle</label></p>
      <p>{num('maxDays', 'En fazla ardışık gün')} {num('busyAt', 'Yoğun gün (giriş + çıkış oda)')} {num('busyExtra', 'Yoğun günde ek D kişi')} {num('nightCAt', 'C blok gece için dolu oda')}</p>
      <p>{Object.entries(cfg.min).map(([k, v]) => <label key={k} style={{ display: 'inline-block', margin: 4 }}>{k.split('|')[0]}{k.split('|')[1] && ` ${k.split('|')[1]} Blok`} · {k.split('|')[2]} vardiyası <input type="number" min="0" style={{ width: 55 }} value={v} onChange={e => setCfg({ ...cfg, min: { ...cfg.min, [k]: +e.target.value } })} /></label>)}</p>
      <div style={{ overflowX: 'auto' }}><table><thead><tr><th>Personel</th><th>Ekip / destek</th><th>Sabit vardiya</th><th>OFF günü</th><th>Blok</th></tr></thead>
        <tbody>{d.staff.map(s => { const p = cfg.people[s.id] || {}; return (<tr key={s.id}><td>{s.full_name}</td>
          <td>{sel(teamOf(s, cfg), v => person(s.id, 'team', v), TEAMS.map(t => [t, t]))}</td>
          <td>{sel(p.fixed, v => person(s.id, 'fixed', v), [['', 'Yok'], ['A', 'A'], ['B', 'B'], ...(/supervisor/i.test(s.title || '') ? [] : [['C', 'C']]), ['E', 'E']])}</td>
          <td>{sel(p.off, v => person(s.id, 'off', v), [['', 'Otomatik'], ...DAYS.map((x, i) => [String(i), x])])}</td>
          <td>{sel(p.block, v => person(s.id, 'block', v), BLOCKS)}</td></tr>); })}</tbody></table></div>
    </details>
    <p>
      {(!live || !d.hasPlan) && <button type="button" className="btn" disabled={busy} onClick={() => setPreview(generate({ ws, cfg, ...d }))}>Taslak oluştur</button>}{' '}
      {!live && <button type="button" className="btn ghost" disabled={busy} onClick={() => save(false)}>Kaydet</button>}{' '}
      <button type="button" className="btn" disabled={busy || !grid} onClick={() => save(true)}>Yayınla ve görevleri yeniden ata</button>{' '}
      <button type="button" className="btn ghost" onClick={async () => { if (await discard('Kapatırsanız elle yaptığınız değişiklikler silinir.')) onClose(); }}>Kapat</button>
    </p>
    {warnings.length > 0 && <details open><summary>{warnings.length} uyarı</summary><ul>{warnings.map((w, i) => <li key={i}>{w}</li>)}</ul></details>}
    {grid && <>
      <h3 id="taslak-duzenle">Taslak plan · değiştirmek için hücreye tıklayın</h3>
      <p>{[['OFF', COLORS.OFF], ['İzin', COLORS.izin], ['Rezidans A Blok', COLORS.A, FG.A], ['Rezidans B Blok', COLORS.B, FG.B], ['Rezidans C Blok', COLORS.C, FG.C], ['A vardiya', ...SHIFT.A], ['B vardiya', ...SHIFT.B], ['C gece', ...SHIFT.C], ['E', ...SHIFT.E]].map(([l, bg, fg]) => <span key={l} style={{ background: tint(bg), color: fg, border: '1px solid var(--line2)', borderRadius: 6, padding: '2px 10px', margin: '0 6px 6px 0', display: 'inline-block' }}>{l}</span>)}</p>
      <div style={{ overflowX: 'auto' }}><table><thead><tr><th style={sticky}>Personel</th>{days.map((x, i) => <th key={x}>{DAYS[i]} {x.slice(8)}</th>)}</tr><StatRows days={days} stats={d.stats} style={sticky} /></thead>
        <tbody>{GROUPS.map(team => {
          const members = d.staff.filter(s => grid[s.id] && inGroup(s, team, cfg)).sort(compareStaff);
          const rez = team === 'Rezidans';
          return members.length > 0 && <Fragment key={team}>
            <tr><th colSpan={8}>{team} ({members.length})</th></tr>
            {members.map(s => <tr key={s.id}>
              <td style={sticky}>{s.full_name}<br /><small>{s.title}</small></td>
              {days.map(day => { const x = grid[s.id][day], bg = tint(colorOf(x, rez)), fg = fgOf(x, rez); return (<td key={day} style={{ background: bg, color: fg, minWidth: 112, padding: 6 }}>
                {ed?.key === s.id + day
                  ? <input autoFocus size={6} placeholder="A+D" aria-label="Özel vardiya kodu" style={{ background: bg, color: fg, fontWeight: 600 }} value={ed.text}
                      onChange={e => setEd({ key: ed.key, text: e.target.value })}
                      onKeyDown={e => { if (e.key === 'Escape') setEd(null); else if (e.key === 'Enter') e.currentTarget.blur(); }}
                      onBlur={() => {
                        const v = parseCode(ed.text); setEd(null);
                        if (v === null) toast('Geçersiz kod. Örnek: A+D (A, B, C, D, E, F, M harflerinin birleşimi) ya da OFF, Y.I');
                        else if (v) cell(s.id, day, { v });
                      }} />
                  : sel(x?.v, v => (v === '__ozel' ? setEd({ key: s.id + day, text: '' }) : cell(s.id, day, { v })),
                      [...CODES.map(c => [c, label(c)]), ...(x?.v && !CODES.includes(x.v) ? [[x.v, x.v]] : []), ['__ozel', 'Özel kod…']],
                      { background: bg, color: fg, fontWeight: 600 })}
                {rez && /^[A-FM]/.test(x?.v || '') && x.v !== 'A.I' && sel(x.block, v => cell(s.id, day, { block: v }), BLOCKS, { background: bg, color: fg, marginTop: 4 })}
              </td>); })}
            </tr>)}
          </Fragment>;
        })}</tbody></table></div>
    </>}
    {preview && <Modal size="wide" title="Taslak önizleme" subtitle={`${fmtD(ws)} – ${fmtD(days[6])}`} onClose={() => setPreview(null)}>
      {(w => w.length > 0 && <details><summary>{w.length} uyarı</summary><ul>{w.map((x, i) => <li key={i}>{x}</li>)}</ul></details>)(check({ ws, cfg, grid: preview, ...d }))}
      <div style={{ overflowX: 'auto' }}><table style={{ fontSize: 13 }}><thead><tr><th style={mini}>Personel</th>{days.map((x, i) => <th key={x} style={mini}>{DAYS[i]} {x.slice(8)}</th>)}</tr><StatRows days={days} stats={d.stats} style={mini} /></thead>
        <tbody>{GROUPS.map(team => {
          const members = d.staff.filter(s => preview[s.id] && inGroup(s, team, cfg)).sort(compareStaff);
          return members.length > 0 && <Fragment key={team}>
            <tr><th colSpan={8} style={mini}>{team}</th></tr>
            {members.map(s => <tr key={s.id}><td style={{ ...mini, textAlign: 'left', whiteSpace: 'nowrap' }}>{s.full_name} <small>{s.title}</small></td>
              {days.map(day => { const x = preview[s.id][day], rez = team === 'Rezidans'; return <td key={day} style={{ ...mini, background: tint(colorOf(x, rez)), color: fgOf(x, rez) }}><b>{x?.v || '-'}</b>{rez && x?.block && <small> {x.block} Blok</small>}</td>; })}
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
