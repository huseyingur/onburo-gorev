'use client';
import { useState, useEffect } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, opDayStr, addDays, fmtD, TEAMS, inDept } from '../lib/util';
import { HandoverBanner, HomeNotes, nowShift } from './handover';
import { TraceSection } from './trace';
import { TASK_SELECT, itemsOf } from './checklist';
import { Icon, Segmented, SearchBox, Empty, DateInput } from './ui';
import { SHIFTS, lower, byDue, isTrace } from './common';
import { fetchAll, Loaded, useTaskScreen, PageHead } from './data';
import { Task, Sections, ShiftGroups } from './task';
import { DutyCard, DUTY_GROUPS } from './duty';
import { CarriedBanner } from './devir';
import { DaySummary, QuickTask } from './home';
import { splitToday, opDayStartIso, isLate } from '../lib/today';
import { closingSoon } from '../lib/closing';

/* ---------- Ekranlar ---------- */
/* Geniş ekranda yan sütun açık, dar ekranda kapalı başlar */
const isWide = () => typeof window !== 'undefined' && window.matchMedia('(min-width:900px)').matches;
export function Mine({ c: base }) {
  const { me } = base; const today = todayStr();
  const [tasks, c, s] = useTaskScreen(base, async () => {
    const since = opDayStartIso(opDayStr());
    // açık görevler + bu operasyon gününde tamamlananlar (yanlışlıkla işaretlenen geri alınabilsin)
    const win = q => q.or(`status.eq.open,and(status.eq.done,completed_at.gte.${since})`).lte('due_date', addDays(today, 7));
    const own = await fetchAll(() => win(supabase.from('tasks').select(TASK_SELECT).eq('assignee', me.id)));
    // Ana görev bana atanmamış olsa bile, bana atanmış alt maddesi olan görevler de gelir
    const { data: its, error } = await supabase.from('task_items').select('task_id, tasks!inner(due_date,status)').eq('assignee', me.id).in('tasks.status', ['open', 'done'])
      .gte('tasks.due_date', addDays(today, -60)).lte('tasks.due_date', addDays(today, 7));
    if (error) throw error;
    const have = new Set(own.map(t => t.id));
    const extra = [...new Set((its || []).map(r => r.task_id))].filter(id => !have.has(id));
    let more = [];
    for (let i = 0; i < extra.length; i += 100) {
      const ids = extra.slice(i, i + 100);
      more = more.concat(await fetchAll(() => win(supabase.from('tasks').select(TASK_SELECT).in('id', ids))));
    }
    // Geciken görevler herkesin ekranına düşer (görünürlük kuralları Vardiya Görevleri ile aynı);
    // başkasının geciken görevini tamamlayan geri alabilsin diye bugün benim tamamladıklarım da gelir
    const late = await fetchAll(() => supabase.from('tasks').select(TASK_SELECT).eq('status', 'open').lt('due_at', new Date().toISOString()));
    const byMe = await fetchAll(() => supabase.from('tasks').select(TASK_SELECT).eq('status', 'done').eq('completed_by', me.id).gte('completed_at', since));
    return [...new Map([...own, ...more, ...late, ...byMe].map(t => [t.id, t])).values()];
  }, [me.id, today]);
  const mine = t => t.assignee === me.id || itemsOf(t).some(i => i.assignee === me.id);
  const now = new Date(); const open = tasks.filter(t => t.status === 'open' && t.due_at);
  const late = open.filter(t => new Date(t.due_at) < now).length;
  const soon = open.filter(t => new Date(t.due_at) >= now && new Date(t.due_at) < new Date(now.getTime() + 2 * 3600e3)).length;
  // başkasının görevi yalnızca geciktiyse ya da ben tamamladıysam listede kalır (geri alınınca süresi geçmemişse düşer)
  const groups = splitToday(tasks.filter(t => mine(t) || isLate(t, now) || t.status === 'done'), now);
  const openCount = groups.open.length + groups.late.filter(mine).length;
  useEffect(() => { base.setMineOpenCount?.(s.ok ? openCount : null); }, [s.ok, openCount]); // eslint-disable-line react-hooks/exhaustive-deps -- base.setMineOpenCount kararlı bir setState
  const [adding, setAdding] = useState(false);
  const duty = DUTY_GROUPS.includes(me.user_group) || base.isMgr;
  return (<>
    <PageHead page="mine" title={false} sub={s.ok ? (openCount ? `${openCount} açık göreviniz var` : 'Açık göreviniz yok') : undefined}>
      {!base.preview && closingSoon(now) && base.can('vardiya_kapat', 'view') && <a className="btn ghost" href="#kapat">Vardiyayı kapat</a>}
      {!base.preview && <button type="button" className="btn" onClick={() => setAdding(true)}><Icon name="manage" size={16} />Görev ekle</button>}
    </PageHead>
    {base.pendingAnn > 0 && (
      <div className="notice is-warn" role="alert">
        <Icon name="alert" size={18} /><b>Duyuruları kontrol ediniz</b><span>{base.pendingAnn} duyuru onayınızı bekliyor.</span>
        <a className="btn sm push" href="#bilgi">Duyuru Merkezi'ne git</a>
      </div>
    )}
    {(late > 0 || soon > 0) && <div className="notice is-warn">{late > 0 && <b>{late} görev gecikti</b>}{late > 0 && soon > 0 && ' · '}{soon > 0 && <span>{soon} görev 2 saat içinde bitiyor</span>}</div>}
    <div className={duty ? 'home' : 'home no-duty'}>
      <div className="home-tasks">
        <CarriedBanner c={base} />
        <Loaded s={s}>
          {!openCount && !groups.late.length && <Empty title="Size atanmış açık görev yok" action={base.can('vardiya', 'view') && <a className="btn ghost" href="#shift">Vardiyanın tüm görevlerine bak</a>} />}
          {groups.late.length > 0 && (
            <div className="grp">
              <h3 className="grph">Geciken <span className="count-quiet">{groups.late.length}</span></h3>
              {groups.late.map(t => <Task key={t.id} t={t} c={c} showCat who={!mine(t)} />)}
            </div>
          )}
          <Sections list={groups.open} c={c} />
          {groups.done.length > 0 && (
            <details className="aside-card">
              <summary><b>Bugün tamamlananlar ({groups.done.length})</b></summary>
              <div className="list">{groups.done.map(t => <Task key={t.id} t={t} c={c} showCat />)}</div>
            </details>
          )}
        </Loaded>
      </div>
      <div className="home-notes"><TraceSection c={base} /></div>
      {duty && <div className="home-duty"><DutyCard c={base} /></div>}
      <div className="home-sum"><DaySummary c={base} /></div>
    </div>
    <div className="home-shiftnotes"><HomeNotes c={base} /></div>
    {adding && <QuickTask c={base} onClose={() => setAdding(false)} />}
  </>);
}
export function ShiftView({ c: base }) {
  const today = opDayStr(); // 08:00'e kadar hâlâ dünün gece (C) vardiyası sürer
  const [date, setDate] = useState(today); const [shift, setShift] = useState('');
  const [find, setFind] = useState(''); const [dept, setDept] = useState(''); const [status, setStatus] = useState(''); // '' hepsi, 'open' açık, 'closed' tamamlanan + iptal
  const [all, c, s] = useTaskScreen(base, async () => {
    const q1 = fetchAll(() => { let q = supabase.from('tasks').select(TASK_SELECT).eq('due_date', date); if (shift) q = q.eq('shift', shift); return q; });
    const q2 = date === today ? fetchAll(() => { let q = supabase.from('tasks').select(TASK_SELECT).eq('status', 'open').lt('due_date', today); if (shift) q = q.eq('shift', shift); return q; }) : Promise.resolve([]);
    const [a, b] = await Promise.all([q1, q2]);
    return [...new Map([...a, ...b].map(t => [t.id, t])).values()];
  }, [date, shift, today]);
  const groupOf = id => base.people.find(p => p.id === id)?.user_group;
  const tasks = all.filter(t => !isTrace(base, t) // takipler yalnızca Bugün ekranındaki Trace / Takip bölümünde
    && inDept(t.audience, [t.assignee, ...itemsOf(t).map(i => i.assignee)].filter(Boolean).map(groupOf), dept));
  const q = lower(find.trim());
  const match = t => (!status || (t.status === 'open') === (status === 'open')) && (!q || [t.title, t.description, c.names[t.assignee], ...itemsOf(t).flatMap(i => [i.label, c.names[i.assignee]])].some(x => lower(x).includes(q)));
  const dayAll = tasks.filter(t => t.due_date === date);
  const day = dayAll.filter(match);
  const late = tasks.filter(t => t.due_date < date && t.status === 'open' && match(t)).sort(byDue);
  const total = dayAll.filter(t => t.status !== 'cancelled').length;
  const done = dayAll.filter(t => t.status === 'done').length;
  const cancelledN = dayAll.filter(t => t.status === 'cancelled').length;
  const nothing = !day.length && !late.length;
  const filtering = !!q || !!status || !!dept;
  const fold = { key: date, force: !!q, closed: status === 'closed' }; // arama ve "Kapalı" filtresinde eşleşmeler gizli kalmasın
  return (<>
    <PageHead page="shift" title="Vardiya Görevleri">
      {c.isMgr && <a className="btn" href="#manage"><Icon name="manage" size={16} />Görev ekle</a>}
    </PageHead>
    {date === today && todayStr() !== today && <div className="notice">Gece vardiyası sürüyor: {fmtD(today)} tarihli C vardiyası görevleri bu günün altında listelenir.</div>}
    <div className="toolbar">
      <div className="datenav">
        <button type="button" className="btn ghost icon" aria-label="Önceki gün" onClick={() => setDate(addDays(date, -1))}><Icon name="left" /></button>
        <DateInput value={date} onChange={e => e.target.value && setDate(e.target.value)} aria-label="Tarih" />
        <button type="button" className="btn ghost icon" aria-label="Sonraki gün" onClick={() => setDate(addDays(date, 1))}><Icon name="right" /></button>
        {date !== today && <button type="button" className="btn ghost" onClick={() => setDate(today)}>Bugün</button>}
      </div>
      <Segmented label="Vardiya" value={shift} onChange={setShift} options={[['', 'Tümü'], ...Object.keys(SHIFTS).map(k => [k, k])]} />
      {c.isMgr && <select aria-label="Departman" value={dept} onChange={e => setDept(e.target.value)}><option value="">Tüm departmanlar</option>{Object.entries(TEAMS).map(([k, t]) => <option key={k} value={k}>{t.label}</option>)}</select>}
      <SearchBox value={find} onChange={setFind} label="Görev veya kişi ara" />
      <Segmented label="Durum" value={status} onChange={setStatus} options={[['', 'Hepsi'], ['open', 'Açık'], ['closed', 'Kapalı']]} />
    </div>
    <div className="split">
      <aside className="split-side" aria-label="Devir özeti">
        <HandoverBanner c={base} open={isWide()} />
      </aside>
      <div className="split-main">
    <Loaded s={s}>
      {total + cancelledN > 0 && (
        <div className="summary">
          <progress value={done} max={total || 1} aria-label="Tamamlanma oranı" />
          <span>{done} / {total} tamamlandı{cancelledN > 0 && ` · ${cancelledN} iptal`}</span>
        </div>
      )}
      {late.length > 0 && <section className="shiftblock is-late"><h2>Geciken açık görevler <span className="count-quiet">{late.length}</span></h2><div className="list">{late.map(t => <Task key={t.id} t={t} c={c} who showCat fold={fold} />)}</div></section>}
      {nothing && (filtering
        ? <Empty title="Aramanızla eşleşen görev yok" action={<button type="button" className="btn ghost" onClick={() => { setFind(''); setStatus(''); setDept(''); }}>Filtreleri temizle</button>} />
        : <Empty title="Bu gün için görev yok">Başka bir tarih veya vardiya seçebilirsiniz.</Empty>)}
      <ShiftGroups list={day} c={c} who now={date === today ? nowShift() : null} fold={fold} />
    </Loaded>
      </div>
    </div>
  </>);
}
export function Unassigned({ c: base }) {
  const [tasks, c, s] = useTaskScreen(base, async () => (await fetchAll(() => supabase.from('tasks').select(TASK_SELECT).is('assignee', null).eq('status', 'open')))
    .filter(t => !itemsOf(t).length).sort(byDue), []);
  const list = tasks.filter(t => !isTrace(base, t));
  return (<>
    <PageHead page="un" title="Atanmamış görevler" sub={'"Kişi ata…" listesinden birini seçip "Ata" düğmesine basın.'} />
    <Loaded s={s}>
      {!list.length && <Empty title="Atanmamış açık görev yok">Tüm açık görevlerin bir sorumlusu var.</Empty>}
      <ShiftGroups list={list} c={c} who />
    </Loaded>
  </>);
}
