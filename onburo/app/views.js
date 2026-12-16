'use client';
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, opDayStr, addDays, dateOf, fmtD, zonedIso } from '../lib/util';
import { HandoverBanner, nowShift } from './handover';
import { TASK_SELECT, itemsOf } from './checklist';
import { Icon, Field, Segmented, SearchBox, Msg, Empty, toast, errText, DateInput } from './ui';
import { SHIFTS, lower, byDue } from './common';
import { fetchAll, Loaded, useTaskScreen, PageHead } from './data';
import { Task, Sections, ShiftGroups } from './task';
import { DutyCard } from './duty';

/* ---------- Ekranlar ---------- */
/* Geniş ekranda yan sütun açık, dar ekranda kapalı başlar */
const isWide = () => typeof window !== 'undefined' && window.matchMedia('(min-width:900px)').matches;
/* Görevlerim yanında: açık takip görevleri (tüm vardiyalar için) */
function FollowBanner({ c }) {
  const mt = c.catList.find(k => k.name === 'Misafir&Takip')?.id;
  const [list, setList] = useState([]); const [err, setErr] = useState(false);
  const [open] = useState(isWide);
  useEffect(() => {
    if (!mt) return;
    supabase.from('tasks').select('id,title,due_date,due_at').eq('category_id', mt).eq('status', 'open').order('due_at').limit(20)
      .then(({ data, error }) => { setErr(!!error); if (!error) setList(data || []); });
  }, [mt, c.ver]);
  if (err) return <div className="notice is-warn" role="alert">Açık takipler yüklenemedi.</div>;
  if (!list.length) return null;
  return (
    <details className="aside-card" open={open}>
      <summary><b>Açık takipler ({list.length})</b><span className="preview">{list[0].title}</span></summary>
      {list.slice(0, 5).map(t => <div key={t.id} className="hn">{t.title}<div className="meta">{fmtD(t.due_date)} – {fmtD(t.due_at ? dateOf(t.due_at) : t.due_date)}</div></div>)}
      {list.length > 5 && <div className="meta">… ve {list.length - 5} takip daha</div>}
      <a className="more" href="#request">Tümünü gör</a>
    </details>
  );
}
export function Mine({ c: base }) {
  const { me } = base; const today = todayStr();
  const [tasks, c, s] = useTaskScreen(base, async () => {
    const win = q => q.eq('status', 'open').lte('due_date', addDays(today, 7)); // yalnızca açık görevler: tamamlanan ve iptal edilenler listeden çıkar
    const own = await fetchAll(() => win(supabase.from('tasks').select(TASK_SELECT).eq('assignee', me.id)));
    // Ana görev bana atanmamış olsa bile, bana atanmış alt maddesi olan görevler de gelir
    const { data: its, error } = await supabase.from('task_items').select('task_id, tasks!inner(due_date,status)').eq('assignee', me.id).eq('tasks.status', 'open')
      .gte('tasks.due_date', addDays(today, -60)).lte('tasks.due_date', addDays(today, 7));
    if (error) throw error;
    const have = new Set(own.map(t => t.id));
    const extra = [...new Set((its || []).map(r => r.task_id))].filter(id => !have.has(id));
    let more = [];
    for (let i = 0; i < extra.length; i += 100) {
      const ids = extra.slice(i, i + 100);
      more = more.concat(await fetchAll(() => win(supabase.from('tasks').select(TASK_SELECT).in('id', ids))));
    }
    return [...own, ...more];
  }, [me.id, today]);
  const now = new Date(); const open = tasks.filter(t => t.status === 'open' && t.due_at);
  const late = open.filter(t => new Date(t.due_at) < now).length;
  const soon = open.filter(t => new Date(t.due_at) >= now && new Date(t.due_at) < new Date(now.getTime() + 2 * 3600e3)).length;
  const openCount = tasks.filter(t => t.status === 'open').length;
  return (<>
    <PageHead page="mine" sub={s.ok ? (openCount ? `${openCount} açık göreviniz var` : 'Açık göreviniz yok') : undefined}>
      {c.isMgr && <a className="btn" href="#manage"><Icon name="manage" size={16} />Görev ekle</a>}
    </PageHead>
    {base.pendingAnn > 0 && (
      <div className="notice is-warn" role="alert">
        <Icon name="alert" size={18} /><b>Duyuruları kontrol ediniz</b><span>{base.pendingAnn} duyuru onayınızı bekliyor.</span>
        <a className="btn sm push" href="#bilgi">Duyuru Merkezi'ne git</a>
      </div>
    )}
    <DutyCard c={base} />
    <div className="split">
      <div className="split-main">
        {(late > 0 || soon > 0) && <div className="notice is-warn">{late > 0 && <b>{late} görev gecikti</b>}{late > 0 && soon > 0 && ' · '}{soon > 0 && <span>{soon} görev 2 saat içinde bitiyor</span>}</div>}
        <Loaded s={s}>
          {!tasks.length && <Empty title="Size atanmış görev yok" action={<a className="btn ghost" href="#shift">Vardiyanın tüm görevlerine bak</a>} />}
          <Sections list={tasks} c={c} />
        </Loaded>
      </div>
      <aside className="split-side" aria-label="Devir ve takip özeti">
        <HandoverBanner c={base} open={isWide()} />
        <FollowBanner c={base} />
      </aside>
    </div>
  </>);
}
export function ShiftView({ c: base }) {
  const today = opDayStr(); // 08:00'e kadar hâlâ dünün gece (C) vardiyası sürer
  const mt = base.catList.find(k => k.name === 'Misafir&Takip')?.id;
  const [date, setDate] = useState(today); const [shift, setShift] = useState('');
  const [find, setFind] = useState(''); const [status, setStatus] = useState(''); // '' hepsi, 'open' açık, 'closed' tamamlanan + iptal
  const [tasks, c, s] = useTaskScreen(base, async () => {
    const q1 = fetchAll(() => { let q = supabase.from('tasks').select(TASK_SELECT).eq('due_date', date); if (shift) q = q.eq('shift', shift); return q; });
    const q2 = date === today ? fetchAll(() => { let q = supabase.from('tasks').select(TASK_SELECT).eq('status', 'open').lt('due_date', today); if (shift) q = q.eq('shift', shift); return q; }) : Promise.resolve([]);
    // Takip görevleri vardiyadan bağımsızdır: başladığı günden itibaren açık oldukça her gün ve her vardiyada görünür
    const q3 = mt ? fetchAll(() => supabase.from('tasks').select(TASK_SELECT).eq('category_id', mt).eq('status', 'open').lte('due_date', date)) : Promise.resolve([]);
    const [a, b, f] = await Promise.all([q1, q2, q3]);
    return [...new Map([...a, ...b, ...f].map(t => [t.id, t])).values()];
  }, [date, shift, today, mt]);
  const isFollowOpen = t => t.category_id === mt && t.status === 'open';
  const q = lower(find.trim());
  const match = t => (!status || (t.status === 'open') === (status === 'open')) && (!q || [t.title, t.description, c.names[t.assignee], ...itemsOf(t).flatMap(i => [i.label, c.names[i.assignee]])].some(x => lower(x).includes(q)));
  const follow = tasks.filter(t => isFollowOpen(t) && match(t)).sort(byDue);
  const dayAll = tasks.filter(t => t.due_date === date && !isFollowOpen(t));
  const day = dayAll.filter(match);
  const late = tasks.filter(t => t.due_date < date && t.status === 'open' && !isFollowOpen(t) && match(t)).sort(byDue);
  const total = dayAll.filter(t => t.status !== 'cancelled').length;
  const done = dayAll.filter(t => t.status === 'done').length;
  const cancelledN = dayAll.filter(t => t.status === 'cancelled').length;
  const nothing = !day.length && !follow.length && !late.length;
  const filtering = !!q || !!status;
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
      <SearchBox value={find} onChange={setFind} label="Görev veya kişi ara" />
      <Segmented label="Durum" value={status} onChange={setStatus} options={[['', 'Hepsi'], ['open', 'Açık'], ['closed', 'Kapalı']]} />
    </div>
    <DutyCard c={base} date={date} shift={shift} />
    <div className="split">
      <div className="split-main">
    <Loaded s={s}>
      {total + cancelledN > 0 && (
        <div className="summary">
          <progress value={done} max={total || 1} aria-label="Tamamlanma oranı" />
          <span>{done} / {total} tamamlandı{cancelledN > 0 && ` · ${cancelledN} iptal`}</span>
        </div>
      )}
      {late.length > 0 && <section className="shiftblock is-late"><h2>Geciken açık görevler <span className="count-quiet">{late.length}</span></h2><div className="list">{late.map(t => <Task key={t.id} t={t} c={c} who showCat fold={fold} />)}</div></section>}
      {follow.length > 0 && <section className="shiftblock"><h2>Açık takipler <span className="count-quiet">{follow.length}</span></h2><div className="list">{follow.map(t => <Task key={t.id} t={t} c={c} who fold={fold} />)}</div></section>}
      {nothing && (filtering
        ? <Empty title="Aramanızla eşleşen görev yok" action={<button type="button" className="btn ghost" onClick={() => { setFind(''); setStatus(''); }}>Filtreleri temizle</button>} />
        : <Empty title="Bu gün için görev yok">Başka bir tarih veya vardiya seçebilirsiniz.</Empty>)}
      <ShiftGroups list={day} c={c} who now={date === today ? nowShift() : null} fold={fold} />
    </Loaded>
      </div>
      <aside className="split-side" aria-label="Devir ve takip özeti">
        <HandoverBanner c={base} open={isWide()} />
        <FollowBanner c={base} />
      </aside>
    </div>
  </>);
}
/* Resepsiyonist: yönetime talep / misafir takibi görevi girer. Yalnızca "Misafir&Takip" kategorisi; vardiya ve gün otomatik */
export function Requests({ c: base }) {
  const cat = base.catList.find(k => k.name === 'Misafir&Takip');
  const [title, setTitle] = useState(''); const [desc, setDesc] = useState(''); const [until, setUntil] = useState('');
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const [tasks, c, s] = useTaskScreen(base, async () => {
    const since = new Date(Date.now() - 7 * 24 * 3600e3).toISOString();
    const q = () => supabase.from('tasks').select(TASK_SELECT).eq('category_id', cat?.id ?? -1);
    const [open, recent] = await Promise.all([fetchAll(() => q().eq('status', 'open')), fetchAll(() => q().neq('status', 'open').gte('created_at', since))]);
    return [...open, ...recent].sort(byDue);
  }, [cat?.id]);
  const send = async e => {
    e.preventDefault(); setMsg('');
    if (!title.trim()) { setMsg('Başlık yazın.'); return; }
    if (!cat) { setMsg('Kategori bulunamadı. Sayfayı yenileyin.'); return; }
    setBusy(true);
    const shift = nowShift(); const day = opDayStr(); // başlangıç: bugün; bitiş: seçilen gün (boşsa bugün) 23:59. Vardiyadan bağımsız görünür
    const end = until || day;
    if (end < day) { setBusy(false); setMsg('Bitiş tarihi bugünden önce olamaz.'); return; }
    const { error } = await supabase.from('tasks').insert({ title: title.trim(), description: desc.trim() || null, category_id: cat.id, shift, due_date: day, due_at: zonedIso(end, '23:59') });
    setBusy(false);
    if (error) { setMsg('Gönderilemedi: ' + errText(error)); return; }
    setTitle(''); setDesc(''); setUntil(''); toast('Talep gönderildi.'); base.bump();
  };
  return (<>
    <PageHead page="request" sub="Misafir talebini veya yönetimden isteğinizi iletin. Herkes görür." />
    <form className="card" onSubmit={send}>
      <Field label="Başlık" required><input value={title} onChange={e => setTitle(e.target.value)} maxLength={200} placeholder="örn. 412 numaralı odaya bebek yatağı" /></Field>
      <Field label="Açıklama" optional><textarea value={desc} onChange={e => setDesc(e.target.value)} /></Field>
      <Field label="Takip bitiş tarihi" optional hint="Bu güne kadar (boşsa yalnızca bugün) her vardiyada görünür; tamamlanınca kapanır."><DateInput className="auto" min={opDayStr()} value={until} onChange={e => setUntil(e.target.value)} /></Field>
      <Msg>{msg}</Msg>
      <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Gönderiliyor…' : 'Talebi gönder'}</button></div>
    </form>
    <section className="shiftblock">
      <h2>Açık talepler ve son 7 günün kapananları</h2>
      <Loaded s={s}>
        {!tasks.length && <Empty title="Talep yok">Yukarıdaki formdan ilk talebi ekleyebilirsiniz.</Empty>}
        <div className="list">{tasks.map(t => <Task key={t.id} t={t} c={c} who />)}</div>
      </Loaded>
    </section>
  </>);
}
export function Unassigned({ c: base }) {
  const mt = base.catList.find(k => k.name === 'Misafir&Takip')?.id; // talep/takip görevleri atanmaz, "atanmamış" sayılmaz
  const [tasks, c, s] = useTaskScreen(base, async () => (await fetchAll(() => supabase.from('tasks').select(TASK_SELECT).is('assignee', null).eq('status', 'open')))
    .filter(t => !itemsOf(t).length && t.category_id !== mt).sort(byDue), [mt]);
  return (<>
    <PageHead page="un" title="Atanmamış görevler" sub={'"Kişi ata…" listesinden birini seçtiğinizde görev hemen o kişiye atanır.'} />
    <Loaded s={s}>
      {!tasks.length && <Empty title="Atanmamış açık görev yok">Tüm açık görevlerin bir sorumlusu var.</Empty>}
      <ShiftGroups list={tasks} c={c} who />
    </Loaded>
  </>);
}
