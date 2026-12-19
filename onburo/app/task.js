'use client';
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, dateOf, timeOf, fmtD, fmtDT, canTake } from '../lib/util';
import { TASK_SELECT, itemsOf, cashOf, ItemsList, CashInfo } from './checklist';
import { Icon, Menu } from './ui';
import { SHIFTS, SHIFT_NAME, nameOf, initials, isChecklist, catColor, byDue } from './common';
import { fetchAll, Loaded, useTaskScreen } from './data';

/* ---------- Görev kartı ve gruplar ---------- */
export function Task({ t, c, who, showCat, inShift, fold }) {
  const cancelled = t.status === 'cancelled';
  const late = t.status === 'open' && t.due_at && new Date(t.due_at) < new Date();
  const mine = t.assignee === c.me.id; const n = c.noteCounts[t.id] || 0;
  const items = itemsOf(t);
  const cash = t.kind === 'cash_handover'; const hasItems = items.length > 0;
  const fresh = !t.template_id && !t.group_id && t.status === 'open';
  const follow = c.catList.find(k => k.id === t.category_id)?.name === 'Misafir&Takip'; // takip: vardiyadan bağımsız, başlangıç–bitiş günleri arası
  const left = items.filter(i => !i.done).length;
  const pending = hasItems && t.status !== 'done' && left > 0; // alt maddeler bitmeden ana görev tamamlanamaz
  // Veritabanı kurallarıyla aynı: yetkisi olmayan kişide kutu kapalı görünür (kayıt zaten reddedilir)
  const h = cashOf(t);
  const canAct = c.isMgr || mine || t.created_by === c.me.id || items.some(i => i.assignee === c.me.id) || (h && (h.giver === c.me.id || h.receiver === c.me.id));
  const tooHard = !canTake(c.myProfile, t.allowed_groups); // grubunuz bu görevi yapamaz
  // Kasa devri dışındaki görevi herkes tamamlayabilir; tamamlananı yalnızca ilgilisi veya tamamlayan geri alır
  const canTick = canAct || (!cash && (t.status !== 'done' || t.completed_by === c.me.id));
  const locked = cancelled || pending || tooHard || (!canTick && !cash);
  const why = cancelled ? 'İptal edilmiş görev' : tooHard ? 'Bu görevi grubunuz yapamaz' : pending ? 'Önce tüm alt maddeleri tamamlayın' : !canTick && !cash ? 'Tamamlanan görevi yalnızca tamamlayan, sorumlusu veya yönetim geri alabilir' : undefined;
  const onCheck = () => (cash && t.status !== 'done' ? c.edit({ kind: 'cash', data: t }) : c.toggle(t, c.patch));
  const cat = c.catList.find(k => k.id === t.category_id);
  const mgrOnly = !!cat?.mgr_only;
  // Yönetim görevleri resepsiyoniste atanamaz (atanırsa kişi görevi göremez)
  const choices = c.people.filter(p => p.id === t.assignee || (p.active && canTake(p, t.allowed_groups) && !(mgrOnly && p.role === 'receptionist')));
  const due = !t.due_at ? fmtD(t.due_date) : dateOf(t.due_at) === todayStr() ? timeOf(t.due_at) : fmtDT(t.due_at);
  return (
    <article className={`task ${t.status === 'done' ? 'done' : ''} ${cancelled ? 'cancelled' : ''} ${late ? 'late' : ''}`}>
      <label className="check" title={why}>
        <input type="checkbox" checked={t.status === 'done'} disabled={locked} onChange={onCheck} aria-label={`Tamamlandı: ${t.title}`} />
      </label>
      <div className="task-body">
        <div className="t">{t.title}</div>
        {t.description && <div className="desc">{t.description}</div>}
        <div className="chips">
          {late && <span className="badge is-late">Gecikti</span>}
          {cancelled && <span className="badge">İptal edildi</span>}
          {fresh && <span className="badge is-new">Yeni</span>}
          {lvl > 1 && <span className="badge" title={`Görev derecesi ${lvl} (1 basit, 5 en zor)`}>Derece {lvl}</span>}
          {cash && <span className="badge is-info">Kasa devri</span>}
          {t.auto_assigned && t.assignee && !cancelled && <span className="badge" title="Shift planına göre otomatik atandı. Elle değiştirirseniz işaret kalkar ve plan bu göreve bir daha dokunmaz.">Plana göre</span>}
          {!follow && !inShift && <span className="shbadge" data-shift={t.shift} title={SHIFT_NAME(t.shift)}>{t.shift}</span>}
          <span className="meta">
            {follow ? `Takip · ${fmtD(t.due_date)} – ${fmtD(t.due_at ? dateOf(t.due_at) : t.due_date)}` : `Son: ${due}`}
          </span>
          {showCat && cat && <span className="meta"><span className="dot" style={{ background: catColor(c.catList, cat.id) }} />{cat.name}</span>}
          {hasItems && !fold && <span className="meta progress-text">{items.length - left}/{items.length} madde</span>}
          {c.isMgr && !cancelled ? (
            <span className="assign-chip">
              {t.assignee && c.names[t.assignee] && <span className="avatar" aria-hidden="true">{initials(c.names[t.assignee])}</span>}
              <select className={`assign ${!t.assignee && !hasItems ? 'is-empty' : ''} ${t.assignee ? 'has-avatar' : ''}`} value={t.assignee || ''} onChange={e => c.assign(t, e.target.value, c.patch)} aria-label={`Sorumlu: ${t.title}`}>
                <option value="" disabled>{hasItems ? 'Ana sorumlu yok' : 'Kişi ata…'}</option>
                {choices.map(p => <option key={p.id} value={p.id}>{nameOf(p)}</option>)}
              </select>
            </span>
          ) : who && (t.assignee || !hasItems) && <span className="meta">{c.names[t.assignee] || 'Atanmamış'}</span>}
        </div>
        {t.status === 'done' && t.completed_at && (
          <div className="desc">✓ {c.names[t.completed_by] || 'Bilinmiyor'} · {dateOf(t.completed_at) === t.due_date ? timeOf(t.completed_at) : fmtDT(t.completed_at)}</div>
        )}
        {cancelled && <div className="desc">İptal sebebi: {t.cancel_reason}{t.cancelled_by ? ` (${c.names[t.cancelled_by] || ''})` : ''}</div>}
        {pending && !cancelled && t.kind === 'normal' && <div className="hint">Tüm maddeler işaretlenince görev kendiliğinden tamamlanır.</div>}
        <ItemsList t={t} c={c} fold={fold} />
        {cash && <CashInfo t={t} c={c} />}
      </div>
      <div className="acts">
        {n > 0 && <button type="button" className="btn quiet notes-btn" aria-label={`Notlar (${n})`} title="Notlar" onClick={() => c.edit({ kind: 'notes', data: t })}>
          <Icon name="note" /><span>{n}</span>
        </button>}
        {c.isMgr && cancelled && <button type="button" className="btn ghost sm" onClick={() => c.reopen(t)}>Yeniden aç</button>}
        <Menu label={`İşlemler: ${t.title}`} items={[
          !n && { label: c.isMgr || mine ? 'Not ekle' : 'Notlar', onClick: () => c.edit({ kind: 'notes', data: t }) },
          c.isMgr && { label: 'Düzenle', onClick: () => c.edit({ kind: 'task', data: t }) },
          (c.isMgr || mine || t.created_by === c.me.id) && t.status === 'open' && { label: 'Görevi iptal et', danger: true, onClick: () => c.edit({ kind: 'cancel', data: t }) },
        ]} />
      </div>
    </article>
  );
}
function ByCategory({ list, c, who, inShift, fold }) {
  const known = c.catList.map(k => [k, list.filter(t => t.category_id === k.id)]);
  const none = list.filter(t => !c.catList.some(k => k.id === t.category_id));
  const groups = [...known, [{ id: null, name: 'Kategorisiz' }, none]].filter(([, l]) => l.length);
  return groups.map(([k, l]) => {
    const title = <><span className="dot" style={{ background: catColor(c.catList, k.id) }} />{k.name}</>;
    const cards = () => [...l].sort(byDue).map(t => <Task key={t.id} t={t} c={c} who={who} inShift={inShift} fold={fold} />);
    return fold ? <FoldGroup key={`${fold.key}-${k.id ?? 'none'}`} title={k.name} color={catColor(c.catList, k.id)} list={l} force={fold.force || fold.closed}>{cards}</FoldGroup> : (
      <div key={k.id ?? 'none'} className="grp">
        <h3 className="grph">{title} <span className="count-quiet">{l.length}</span></h3>
        {cards()}
      </div>
    );
  });
}
/* Açılır/kapanır kategori: açık görevi olan açık, hepsi biten kapalı başlar */
function FoldGroup({ title, color, list, force, children }) {
  const [own, setOpen] = useState(() => list.some(t => t.status === 'open'));
  const open = force || own;
  const active = list.filter(t => t.status !== 'cancelled');
  const done = active.filter(t => t.status === 'done').length;
  const late = list.filter(t => t.status === 'open' && t.due_at && new Date(t.due_at) < new Date()).length;
  return (
    <div className="grp">
      <h3 className="grph">
        <button type="button" className="foldbtn" style={{ '--cat': color }} aria-expanded={open} onClick={() => setOpen(!open)}>
          <Icon name={open ? 'down' : 'right'} size={16} />{title}
          <span className="count-quiet">{done}/{active.length}</span>
          {late > 0 && <span className="badge is-late">{late} gecikti</span>}
        </button>
      </h3>
      {open && children()}
    </div>
  );
}
/* Bir grubun görevleri (Gruplar sekmesi) */
export function GroupTasks({ g, base }) {
  const [tasks, c, s] = useTaskScreen(base, () => fetchAll(() => supabase.from('tasks').select(TASK_SELECT).eq('group_id', g.id).order('due_at')), [g.id]);
  return (
    <Loaded s={s} rows={2}>
      {!tasks.length ? <p className="meta">Bu grup için görev yok.</p> : <div className="list">{[...tasks].sort(byDue).map(t => <Task key={t.id} t={t} c={c} who />)}</div>}
    </Loaded>
  );
}
/* Sıra: şablondan üretilmeyen (yeni) görevler en üstte, Checklist kategorisi en altta */
export function Sections({ list, c, who, inShift, fold }) {
  const fresh = list.filter(t => !t.template_id && !t.group_id);
  const rest = list.filter(t => t.template_id || t.group_id);
  const other = rest.filter(t => !isChecklist(c, t));
  const chk = rest.filter(t => isChecklist(c, t));
  return (<>
    {fresh.length > 0 && (
      <div className="grp">
        <h3 className="grph is-new">Yeni görevler <span className="count-quiet">{fresh.length}</span></h3>
        {[...fresh].sort(byDue).map(t => <Task key={t.id} t={t} c={c} who={who} inShift={inShift} fold={fold} />)}
      </div>
    )}
    <ByCategory list={other} c={c} who={who} inShift={inShift} fold={fold} />
    <ByCategory list={chk} c={c} who={who} inShift={inShift} fold={fold} />
  </>);
}
export function ShiftGroups({ list, c, who, now, fold }) {
  return Object.keys(SHIFTS).map(s => {
    const l = list.filter(t => t.shift === s);
    return l.length > 0 && (
      <section key={s} className="shiftblock" data-shift={s}>
        <h2><span className="shbadge" aria-hidden="true">{s}</span>{SHIFT_NAME(s)} <span className="meta">{s === 'C' ? 'gece: ertesi gün 00:01–08:00' : SHIFTS[s].split('(')[1].slice(0, -1)}</span>{now === s && <span className="shbadge now">Şu an</span>}</h2>
        <Sections list={l} c={c} who={who} inShift fold={fold} />
      </section>
    );
  });
}
