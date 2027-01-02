'use client';
import { useEffect, useState, useRef } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, addDays, SHIFT_END, NIGHT_END, shiftDateOf, timeOf, fmtDT, toLocalInput, occursOn, zonedIso, visibleRoleGroups, canTake, TEAMS, GROUPS, SHIFT_START, deptOf } from '../lib/util';
import { taskFromTemplate } from '../lib/recurrence';
import { LINKLER } from '../lib/envanter/link';
import { nowShift } from './handover';
import { assignNew, assignedText } from './assign';
import { ItemsEditor } from './checklist';
import { Field, Msg, toast, ask, errText, Loading, LoadError, useModalClean, DateInput, TimeInput } from './ui';
import { SHIFTS, SHIFT_NAME, SHIFT_SHORT, NIGHT_HINT, autoDue, nameOf, DAYS, REPEATS, taskCats } from './common';
import { useLoad, Loaded } from './data';

/* Görevi hangi kullanıcı grupları yapabilir: hiçbiri işaretli değilse herkes (v60). Görünürlük (ekip) seçiminden ayrıdır. */
export function GroupPicker({ value, onChange, audience }) {
  const toggle = k => onChange(value.includes(k) ? value.filter(x => x !== k) : [...value, k]);
  const toggleGroup = g => onChange(g.roles.every(r => value.includes(r)) ? value.filter(x => !g.roles.includes(x)) : [...new Set([...value, ...g.roles])]);
  return (
    <div className="field">
      <span className="label">Bu işi kimler yapabilir?</span>
      <div className="pills" role="group" aria-label="Yapabilecekler">
        <label className="pill"><input type="checkbox" checked={!value.length} onChange={() => onChange([])} />Hepsi</label>
      </div>
      {visibleRoleGroups(audience).map(g => (
        <div key={g.key} className="rolegroup" role="group" aria-label={g.label}>
          <button type="button" className="btn ghost sm" onClick={() => toggleGroup(g)} title="Gruptaki tüm rolleri seç / bırak">{g.label}</button>
          <div className="pills">{g.roles.map(k => (
            <label key={k} className="pill"><input type="checkbox" checked={value.includes(k)} onChange={() => toggle(k)} />{GROUPS[k].label}</label>
          ))}</div>
        </div>
      ))}
      <div className="hint">Hiçbiri işaretli değilse herkes yapabilir. Trainee, GR ve Kort gruplarına hiçbir görev atanmaz.</div>
    </div>
  );
}

/* ---------- Görev formu (yeni / düzenle / şablon düzenle) ---------- */
export function TaskForm({ mode, initial, c, onSaved, onCancel, onPreset }) {
  const isTpl = mode === 'tpl-edit'; const isNew = mode === 'new'; const i = initial || {};
  const startShift = i.shift || (isNew ? nowShift() : 'A');
  const [f, setF] = useState({
    title: i.title || '', description: i.description || '', category_id: i.category_id ?? (taskCats(c.catList)[0]?.id || ''),
    shift: startShift, assignee: i.assignee || '',
    dmode: i.dmode || 'exact', due_local: i.due_at ? toLocalInput(i.due_at) : autoDue(startShift), due_pick: isNew ? 'auto' : 'manual', rel_n: i.rel_n || 2, rel_unit: i.rel_unit || 'saat',
    repeat: isTpl ? i.recurrence : 'none', weekdays: i.weekdays || [1, 2, 3, 4, 5, 6, 7], due_time: (i.due_time || '').slice(0, 5),
    tmode: i.due_after_min ? 'after' : i.due_time ? 'time' : 'end', // tekrarlayan görevde bitiş: vardiya sonu / belirli saat / vardiya başladıktan sonra
    after_n: i.due_after_min ? (i.due_after_min % 60 === 0 ? i.due_after_min / 60 : i.due_after_min) : 1, after_unit: i.due_after_min && i.due_after_min % 60 !== 0 ? 'dakika' : 'saat',
    link: i.link || '',
    kind: i.kind || 'normal', allowed: i.allowed_groups?.length ? i.allowed_groups : [], // boş = herkes yapabilir
    audience: i.audience?.length ? i.audience : (isNew && deptOf(c.me.user_group) ? [deptOf(c.me.user_group)] : []), // boş = hepsi (tüm gruplar görür); Shift Leader kendi departmanıyla başlar
    shifts: i.series?.length ? i.series.map(t => t.shift) : [startShift], // tekrarlayan görev: seçili vardiyalar ve her vardiyanın sorumlusu
    by: i.series?.length ? Object.fromEntries(i.series.map(t => [t.shift, t.assignee || ''])) : isTpl ? { [startShift]: i.assignee || '' } : {}
  });
  const [msg, setMsg] = useState('');
  const [busy, setBusy] = useState(false); const saving = useRef(false); // çift tıklamada iki görev oluşmasın
  const [items, setItems] = useState([]); // şablonun alt maddeleri: { label, by: { vardiya: kişiId } }
  // Alt maddeler yüklenmeden kaydedilirse mevcut maddeler silinir; bu yüzden durum takip edilir
  const [itemsLoad, setItemsLoad] = useState({ ok: !isTpl, error: null }); const [itemsTry, setItemsTry] = useState(0);
  const set = (k, v) => setF(x => ({ ...x, [k]: v }));
  const recurring = isTpl || (isNew && f.repeat !== 'none');
  const multi = recurring; // birden çok vardiya seçilebilir; her vardiya için ayrı şablon saklanır, düzenleme hepsini birlikte günceller
  const shiftList = multi ? f.shifts : [f.shift];
  const mgrOnly = !!c.catList.find(k => String(k.id) === String(f.category_id))?.mgr_only;
  const isRec = id => c.people.find(p => p.id === id)?.role === 'receptionist';
  useEffect(() => {
    if (!isTpl) return;
    const S = i.series?.length ? i.series : [i];
    supabase.from('template_items').select('template_id,label,assignee,sort').in('template_id', S.map(t => t.id)).order('sort')
      .then(({ data, error }) => {
        if (error) { setItemsLoad({ ok: false, error }); return; }
        const shiftOf = Object.fromEntries(S.map(t => [t.id, t.shift])); const byLabel = new Map();
        for (const x of data || []) { // aynı maddeler vardiyalar arasında birleştirilir; her vardiyanın kişisi ayrı tutulur
          const it = byLabel.get(x.label) || { label: x.label, by: {} };
          it.by[shiftOf[x.template_id]] = x.assignee || ''; byLabel.set(x.label, it);
        }
        setItems([...byLabel.values()]);
        setItemsLoad({ ok: true, error: null });
      });
  }, [isTpl, i.id, i.series, itemsTry]); // eslint-disable-line react-hooks/exhaustive-deps -- i yalnızca id ve series için kullanılıyor
  const toggleShift = s => setF(x => {
    const on = x.shifts.includes(s);
    return { ...x, shifts: Object.keys(SHIFTS).filter(k => (k === s ? !on : x.shifts.includes(k))) };
  });
  const changeShift = s => { // tekil vardiya seçimi (şablon düzenleme / tek seferlik): kişiler yeni vardiyaya taşınır
    setItems(its => its.map(it => ({ ...it, by: { ...it.by, [s]: it.by?.[f.shift] || '' } })));
    setF(x => ({ ...x, shift: s, due_local: x.due_pick === 'manual' ? x.due_local : autoDue(s, x.due_pick === 'tomorrow') }));
  };
  const setDue = (d, t) => setF(x => ({ ...x, due_local: `${d}T${t}`, due_pick: 'manual' }));
  const pickTomorrow = () => setF(x => ({ ...x, due_pick: 'tomorrow', due_local: `${addDays(todayStr(), 1)}T${x.due_local.slice(11, 16) || SHIFT_END[x.shift]}` }));

  const save = async e => {
    e.preventDefault(); setMsg('');
    if (saving.current) return;
    if (f.kind === 'normal' && !itemsLoad.ok) { setMsg('Alt maddeler henüz yüklenmedi. Yüklendikten sonra tekrar kaydedin.'); return; }
    saving.current = true; setBusy(true);
    try { await persist(); } catch (x) { setMsg('Kaydedilemedi: ' + errText(x)); }
    saving.current = false; setBusy(false);
  };
  const persist = async () => {
    if (!f.title.trim()) { setMsg('Görev başlığını yazın.'); return; }
    const mk = (s, who) => ({ title: f.title.trim(), description: f.description || null, category_id: f.category_id || null, shift: s, assignee: who || null, kind: f.kind, allowed_groups: f.allowed.length ? f.allowed : null, audience: f.audience.length ? f.audience : null, link: f.link || null });
    const base = mk(f.shift, f.assignee);
    const wd = f.repeat === 'weekly' ? f.weekdays : [1, 2, 3, 4, 5, 6, 7];
    if (f.repeat === 'weekly' && !wd.length) { setMsg('En az bir gün seçin.'); return; }
    if (multi && !f.shifts.length) { setMsg('En az bir vardiya seçin.'); return; }
    const NIGHT_MSG = 'C vardiyası ertesi gün 00:01-08:00 arasındadır; son saat 08:00\'i geçemez.';
    const afterMin = Math.round(Number(f.after_n) * (f.after_unit === 'saat' ? 60 : 1));
    if (recurring && f.tmode === 'time' && !f.due_time) { setMsg('Son saati girin veya "Vardiya sonu" seçin.'); return; }
    if (recurring && f.tmode === 'after' && !(afterMin >= 1 && afterMin <= 480)) { setMsg('Süre 1 dakika ile 8 saat (vardiya süresi) arasında olmalı.'); return; }
    if (recurring && f.tmode === 'after' && shiftList.includes('C') && afterMin > 479) { setMsg(NIGHT_MSG); return; }
    if (recurring && f.tmode === 'time' && shiftList.includes('C') && f.due_time > NIGHT_END) { setMsg(NIGHT_MSG); return; }
    const dueCols = { due_time: f.tmode === 'time' ? f.due_time : null, due_after_min: f.tmode === 'after' ? afterMin : null };
    const cleanFor = s => (recurring && f.kind === 'normal' ? items.filter(x => x.label.trim()).map((x, n) => ({ label: x.label.trim(), assignee: x.by?.[s] || null, sort: n })) : []);
    const whoFor = s => (multi ? f.by[s] : f.assignee) || null;
    if (mgrOnly && shiftList.some(s => isRec(whoFor(s)) || cleanFor(s).some(x => isRec(x.assignee)))) { setMsg('Yönetim kategorisindeki görevler resepsiyonistlere atanamaz.'); return; }
    const weak = id => id && !canTake(c.people.find(p => p.id === id), f.allowed);
    if (shiftList.some(s => weak(whoFor(s)) || cleanFor(s).some(x => weak(x.assignee)))) { setMsg('Seçilen kullanıcının grubu bu görevi yapamaz. Yapabilen grupları değiştirin veya başka kişi seçin.'); return; }
    const syncItems = async (tid, clean) => {
      const d = await supabase.from('template_items').delete().eq('template_id', tid);
      if (d.error || !clean.length) return d.error;
      return (await supabase.from('template_items').insert(clean.map(x => ({ ...x, template_id: tid })))).error;
    };
    let error; let assigned = ''; // yeni görevde otomatik atama sonucu
    if (recurring) {
      const done = []; const today = todayStr();
      const old = isTpl ? (i.series?.length ? i.series : [i]) : [];
      for (const s of f.shifts) { // her vardiya için ayrı tekrarlayan görev; düzenlemede mevcut olanlar güncellenir, yeni işaretlenen vardiya eklenir
        const row = mk(s, whoFor(s)); const ex = old.find(t => t.shift === s);
        const cols = { ...row, recurrence: f.repeat, weekdays: wd, ...dueCols };
        const { data, error: e1 } = ex ? await supabase.from('templates').update(cols).eq('id', ex.id).select().single() : await supabase.from('templates').insert(cols).select().single();
        error = e1;
        if (!error) error = await syncItems(data.id, cleanFor(s)); // önce maddeler: bugünün görevi eklenince tetikleyici bunları kopyalar
        if (!error && !ex && occursOn(data, today)) error = (await supabase.from('tasks').insert(taskFromTemplate(data, today))).error;
        if (error) {
          if (done.length) { setMsg(`${done.join(', ')} vardiyası kaydedildi, ${s} kaydedilemedi: ${error.message}. Aynı vardiyayı tekrar eklememek için "Tekrarlayan" listesini kontrol edin.`); c.bump(); return; }
          break;
        }
        done.push(s);
      }
      // İşareti kaldırılan vardiyalar durdurulur (silinmez; "Durdurulanlar" listesinden devam ettirilebilir)
      const gone = old.filter(t => !f.shifts.includes(t.shift));
      if (!error && gone.length) error = (await supabase.from('templates').update({ active: false }).in('id', gone.map(t => t.id))).error;
      // Otomatik atama açıksa bugünkü yeni görev de plana göre dağıtılır (kapalıysa ya da yetki yoksa sessizce atlanır)
      if (!error && done.length) await supabase.rpc('apply_plan_assignments', { p_from: today, p_to: today });
    } else {
      let due_at;
      if (f.dmode === 'exact') { if (f.due_local.length < 16) { setMsg('Tarih ve saat girin.'); return; } due_at = zonedIso(f.due_local.slice(0, 10), f.due_local.slice(11, 16)); }
      else { const n = Number(f.rel_n); if (!(n > 0)) { setMsg('Süre 0\'dan büyük olmalı.'); return; } due_at = new Date(Date.now() + n * (f.rel_unit === 'saat' ? 3600e3 : 86400e3)).toISOString(); }
      if (f.shift === 'C' && timeOf(due_at) > NIGHT_END) { setMsg(NIGHT_MSG); return; }
      const row = { ...base, due_at, due_date: shiftDateOf(f.shift, due_at) };
      if (isNew) {
        const id = crypto.randomUUID();
        ({ error } = await supabase.from('tasks').insert({ ...row, id }));
        if (!error && row.kind === 'normal') assigned = assignedText(c.names, row.assignee || await assignNew(id));
      } else ({ error } = await supabase.from('tasks').update(row).eq('id', i.id));
    }
    if (error) setMsg('Kaydedilemedi: ' + errText(error));
    else { toast(isTpl || recurring ? 'Tekrarlayan görev kaydedildi.' : 'Görev kaydedildi.' + assigned); onSaved(); }
  };
  const savePreset = async () => {
    if (!f.title.trim()) { setMsg('Önce görev başlığını yazın.'); return; }
    const name = await ask({ title: 'Hızlı şablon olarak kaydet', label: 'Şablon adı', input: f.title.trim(), confirm: 'Kaydet' }); if (!name) return;
    const rel = f.dmode === 'rel' && Number(f.rel_n) > 0;
    const { error } = await supabase.from('task_presets').insert({ name: name.trim(), title: f.title.trim(), description: f.description || null,
      category_id: f.category_id || null, shift: f.shift, assignee: f.assignee || null, allowed_groups: f.allowed.length ? f.allowed : null, link: f.link || null, due_n: rel ? Number(f.rel_n) : null, due_unit: rel ? f.rel_unit : null });
    if (error) setMsg('Şablon kaydedilemedi: ' + errText(error)); else { setMsg(''); toast('Şablon kaydedildi.'); if (onPreset) onPreset(); }
  };
  const del = async () => {
    if (!(await ask({ title: 'Görev kalıcı olarak silinsin mi?', body: 'Silinen görev raporlardan da çıkar. Yalnızca yapılmayacaksa "Görevi iptal et" kullanın.', confirm: 'Kalıcı olarak sil', danger: true }))) return;
    const { error } = await supabase.from('tasks').delete().eq('id', i.id);
    if (error) setMsg('Silinemedi: ' + errText(error)); else { toast('Görev silindi.'); onSaved(); }
  };

  // Ekip seçimi daralınca görünmeyen gruplardaki roller seçimden düşer; atanan kişi artık yapamıyorsa atama kalkar
  const setAudience = aud => setF(x => {
    const vis = visibleRoleGroups(aud).flatMap(g => g.roles);
    const allowed = x.allowed.filter(r => vis.includes(r));
    return { ...x, audience: aud, allowed, assignee: canTake(c.people.find(p => p.id === x.assignee), allowed) ? x.assignee : '' };
  });
  const staffOptions = () => c.people.filter(p => p.active && canTake(p, f.allowed) && !(mgrOnly && p.role === 'receptionist')).map(p => <option key={p.id} value={p.id}>{nameOf(p)}</option>);
  const modal = !isNew;
  return (
    <form className={modal ? 'form' : 'form card'} onSubmit={save}>
      <fieldset>
        <legend>Görev</legend>
        <Field label="Görev başlığı" required><input value={f.title} onChange={e => set('title', e.target.value)} data-autofocus={modal || undefined} /></Field>
        <Field label="Açıklama" optional><textarea value={f.description} onChange={e => set('description', e.target.value)} /></Field>
        <div className="grid">
          <Field label="Kategori"><select value={f.category_id} onChange={e => set('category_id', e.target.value)}>{taskCats(c.catList).map(k => <option key={k.id} value={k.id}>{k.name}{k.mgr_only ? ' (yalnızca yönetim)' : ''}</option>)}</select></Field>
          {(isNew || isTpl) && <Field label="Tekrar"><select value={f.repeat} onChange={e => set('repeat', e.target.value)}>{Object.entries(REPEATS).filter(([k]) => !(isTpl && k === 'none')).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></Field>}
        </div>
        {c.isMgr && (
          <Field label="Bağlantı" optional hint="Görev kartında ilgili sayfaya giden düğme görünür.">
            <select value={f.link} onChange={e => set('link', e.target.value)}><option value="">Yok</option>{Object.entries(LINKLER).map(([k, l]) => <option key={k} value={k}>{l.label}</option>)}</select>
          </Field>
        )}
        <div className="field">
          <span className="label">Görevi hangi gruplar görsün?</span>
          <div className="pills" role="group" aria-label="Görünürlük">
            <label className="pill"><input type="checkbox" checked={!f.audience.length} onChange={() => setAudience([])} />Hepsi</label>
            {Object.entries(TEAMS).map(([k, t]) => (
              <label key={k} className="pill" title={t.groups.map(g => GROUPS[g].label).join(', ')}>
                <input type="checkbox" checked={f.audience.includes(k)} onChange={() => setAudience(f.audience.includes(k) ? f.audience.filter(x => x !== k) : [...f.audience, k])} />{t.label}
              </label>
            ))}
          </div>
          <span className="hint">Yönetici, Manager ve Süpervizör tüm görevleri görür. Göreve atanan kişi, grubu seçili olmasa da görevi görür.</span>
        </div>
        <GroupPicker value={f.allowed} audience={f.audience} onChange={v => set('allowed', v)} />
        {f.repeat === 'weekly' && <div className="field"><span className="label">Günler</span><div className="pills" role="group" aria-label="Günler">{DAYS.map((d, n) => <label key={d} className="pill"><input type="checkbox" checked={f.weekdays.includes(n + 1)} onChange={e => set('weekdays', e.target.checked ? [...f.weekdays, n + 1] : f.weekdays.filter(x => x !== n + 1))} />{d}</label>)}</div></div>}
      </fieldset>

      <fieldset>
        <legend>Vardiya ve sorumlu</legend>
        <div className="field">
          <span className="label">{multi ? 'Vardiya (birden çok seçebilirsiniz)' : 'Vardiya'}</span>
          <div className="pills" role="group" aria-label="Vardiya">
            {Object.keys(SHIFTS).map(k => (
              <label key={k} className="pill" title={SHIFTS[k]}>
                {multi
                  ? <input type="checkbox" checked={f.shifts.includes(k)} onChange={() => toggleShift(k)} />
                  : <input type="radio" name={`shift-${mode}`} checked={f.shift === k} onChange={() => changeShift(k)} />}
                {SHIFT_SHORT[k]}
              </label>
            ))}
          </div>
          {shiftList.includes('C') && <div className="hint">{NIGHT_HINT}</div>}
          {isTpl && (i.series?.length || 0) > 0 && <div className="hint">Değişiklikler işaretli tüm vardiyalara uygulanır. İşareti kaldırdığınız vardiya durdurulur, yeni işaretlediğiniz eklenir.</div>}
        </div>
        <div className="grid">
          {multi
            ? f.shifts.map(s => <Field key={s} label={f.shifts.length > 1 ? `Sorumlu (${SHIFT_NAME(s)})` : 'Sorumlu'}><select value={f.by[s] || ''} onChange={e => set('by', { ...f.by, [s]: e.target.value })}><option value="">Atanmamış</option>{staffOptions()}</select></Field>)
            : <Field label="Sorumlu" hint={isNew && f.kind === 'normal' ? '"Atanmamış" bırakırsanız vardiya planına göre atanır.' : undefined}><select value={f.assignee} onChange={e => set('assignee', e.target.value)}><option value="">Atanmamış</option>{staffOptions()}</select></Field>}
        </div>
        {recurring && f.kind === 'normal' && (itemsLoad.ok
          ? <ItemsEditor items={items} setItems={setItems} people={c.people} mgrOnly={mgrOnly} shifts={shiftList} allowed={f.allowed} />
          : itemsLoad.error ? <LoadError error={itemsLoad.error} onRetry={() => { setItemsLoad({ ok: false, error: null }); setItemsTry(n => n + 1); }} /> : <Loading rows={2} />)}
      </fieldset>

      <fieldset>
        <legend>Son tarih</legend>
        {recurring ? (
          <>
            <div className="pills" role="group" aria-label="Bitiş türü">
              <label className="pill"><input type="radio" name={`tmode-${mode}`} checked={f.tmode === 'end'} onChange={() => set('tmode', 'end')} />Vardiya sonu</label>
              <label className="pill"><input type="radio" name={`tmode-${mode}`} checked={f.tmode === 'time'} onChange={() => set('tmode', 'time')} />Belirli saat</label>
              <label className="pill"><input type="radio" name={`tmode-${mode}`} checked={f.tmode === 'after'} onChange={() => set('tmode', 'after')} />Vardiya başladıktan sonra</label>
            </div>
            {f.tmode === 'end' && <p className="hint">{shiftList.length === 1 ? `Vardiya bitişi: ${SHIFT_END[shiftList[0]]}` : 'Her vardiya kendi bitişinde'}.</p>}
            {f.tmode === 'time' && <Field label="Son saat" required><TimeInput value={f.due_time} onChange={e => set('due_time', e.target.value)} /></Field>}
            {f.tmode === 'after' && (
              <Field label="Vardiya başladıktan en geç" hint={`Her vardiya kendi başlangıcına göre hesaplanır (${shiftList.map(s => `${s}: ${SHIFT_START[s]}`).join(', ')}). En fazla 8 saat.`}>
                <div className="row"><input type="number" min="1" max="480" step="1" value={f.after_n} onChange={e => set('after_n', e.target.value)} aria-label="Süre" />
                  <select value={f.after_unit} onChange={e => set('after_unit', e.target.value)} aria-label="Birim"><option value="saat">saat</option><option value="dakika">dakika</option></select></div>
              </Field>
            )}
          </>
        ) : (<>
          <div className="pills" role="group" aria-label="Son tarih türü">
            <label className="pill"><input type="radio" name={`dmode-${mode}`} checked={f.dmode === 'exact'} onChange={() => set('dmode', 'exact')} />Tarih ve saat</label>
            <label className="pill"><input type="radio" name={`dmode-${mode}`} checked={f.dmode === 'rel'} onChange={() => set('dmode', 'rel')} />Şimdiden itibaren süre</label>
          </div>
          {f.dmode === 'exact'
            ? <div className="inline wrap">
                <DateInput value={f.due_local.slice(0, 10)} onChange={e => setDue(e.target.value, f.due_local.slice(11, 16))} required aria-label="Son tarih" />
                <TimeInput value={f.due_local.slice(11, 16)} onChange={e => setDue(f.due_local.slice(0, 10), e.target.value)} required aria-label="Son saat" />
                <button type="button" className="btn ghost" onClick={pickTomorrow}>Yarın</button>
              </div>
            : <div className="inline"><input className="num" type="number" min="1" value={f.rel_n} onChange={e => set('rel_n', e.target.value)} aria-label="Süre" />
                <select className="auto" value={f.rel_unit} onChange={e => set('rel_unit', e.target.value)} aria-label="Süre birimi"><option value="saat">saat</option><option value="gün">gün</option></select><span className="meta">sonra</span></div>}
        </>)}
      </fieldset>

      <Msg>{msg}</Msg>
      <div className="actions">
        <button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : isNew ? 'Görevi oluştur' : 'Kaydet'}</button>
        {onCancel && <button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button>}
        {isNew && !recurring && <button type="button" className="btn ghost" onClick={savePreset}>Şablon olarak kaydet</button>}
        {mode === 'task-edit' && <button type="button" className="btn danger push" onClick={del}>Görevi sil</button>}
      </div>
    </form>
  );
}
/* ---------- İptal ve notlar ---------- */
export function CancelForm({ t, c, onCancel, onDone }) {
  const [reason, setReason] = useState(''); const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const save = async e => {
    e.preventDefault();
    if (reason.trim().length < 3) { setMsg('İptal sebebini yazın (en az 3 karakter).'); return; }
    setBusy(true);
    const { data, error } = await supabase.from('tasks').update({ status: 'cancelled', cancel_reason: reason.trim(), cancelled_at: new Date().toISOString(), cancelled_by: c.me.id }).eq('id', t.id).select('id');
    setBusy(false);
    if (error || !data?.length) setMsg('İptal edilemedi: ' + (error ? errText(error) : 'kayıt bulunamadı veya yetkiniz yok.')); else onDone();
  };
  return (
    <form onSubmit={save}>
      <Field label="İptal sebebi" required hint="En az 3 karakter. Sebep görevde herkese görünür."><textarea value={reason} onChange={e => setReason(e.target.value)} data-autofocus /></Field>
      <Msg>{msg}</Msg>
      <div className="actions">
        <button className="btn danger-solid" disabled={busy}>{busy ? 'İptal ediliyor…' : 'Görevi iptal et'}</button>
        <button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button>
      </div>
    </form>
  );
}
export function NotesPanel({ t, c }) {
  const [body, setBody] = useState(''); const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const [bumpN, setBumpN] = useState(0); const clean = useModalClean();
  const canAdd = c.isMgr || t.assignee === c.me.id;
  const s = useLoad(async () => {
    const { data, error } = await supabase.from('task_notes').select('*').eq('task_id', t.id).order('created_at');
    if (error) throw error; return data || [];
  }, bumpN, [t.id]);
  const notes = s.data;
  const add = async e => {
    e.preventDefault(); if (!body.trim()) { setMsg('Not yazın.'); return; }
    setBusy(true);
    const { error } = await supabase.from('task_notes').insert({ task_id: t.id, author: c.me.id, body: body.trim() });
    setBusy(false);
    if (error) setMsg('Not eklenemedi: ' + errText(error)); else { setBody(''); setMsg(''); clean(); setBumpN(x => x + 1); c.bump(); }
  };
  return (<>
    <Loaded s={s} rows={1}>
      {!notes.length && <p className="meta">Henüz not yok.</p>}
      {notes.map(n => (
        <div className="note" key={n.id}>
          <div className="meta"><b>{c.names[n.author] || 'Kullanıcı'}</b> · {fmtDT(n.created_at)}</div>
          <div className="pre">{n.body}</div>
        </div>))}
    </Loaded>
    {canAdd ? (
      <form onSubmit={add}>
        <Field label="Yeni not"><textarea value={body} onChange={e => setBody(e.target.value)} /></Field>
        <Msg>{msg}</Msg>
        <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Ekleniyor…' : 'Not ekle'}</button></div>
      </form>
    ) : <p className="hint">Notu yalnızca görevin sorumlusu veya yönetim ekleyebilir.</p>}
  </>);
}
/* ---------- Görev şablonu formu ---------- */
export function PresetForm({ initial, c, onSaved, onCancel }) {
  const i = initial || {};
  const [f, setF] = useState({ name: i.name || '', title: i.title || '', description: i.description || '', category_id: i.category_id ?? (taskCats(c.catList)[0]?.id || ''),
    shift: i.shift || 'A', assignee: i.assignee || '', link: i.link || '', allowed: i.allowed_groups?.length ? i.allowed_groups : [], due_n: i.due_n || '', due_unit: i.due_unit || 'saat' });
  const [msg, setMsg] = useState(''); const set = (k, v) => setF(x => ({ ...x, [k]: v }));
  const [busy, setBusy] = useState(false);
  const save = async e => {
    e.preventDefault(); setMsg(''); setBusy(true);
    const row = { name: f.name.trim(), title: f.title.trim(), description: f.description || null, category_id: f.category_id || null, shift: f.shift,
      assignee: f.assignee || null, link: f.link || null, allowed_groups: f.allowed.length ? f.allowed : null, due_n: f.due_n ? Number(f.due_n) : null, due_unit: f.due_n ? f.due_unit : null };
    const q = supabase.from('task_presets');
    const { data, error } = await (i.id ? q.update(row).eq('id', i.id) : q.insert(row)).select('id');
    setBusy(false);
    if (error || !data?.length) setMsg('Kaydedilemedi: ' + (error ? errText(error) : 'kayıt bulunamadı veya yetkiniz yok.')); else onSaved();
  };
  return (
    <form onSubmit={save}>
      <Field label="Şablon adı" required hint="Listede bu adla görünür."><input value={f.name} onChange={e => set('name', e.target.value)} data-autofocus /></Field>
      <Field label="Görev başlığı" required><input value={f.title} onChange={e => set('title', e.target.value)} /></Field>
      <Field label="Açıklama" optional><textarea value={f.description} onChange={e => set('description', e.target.value)} /></Field>
      <div className="grid">
        <Field label="Kategori"><select value={f.category_id} onChange={e => set('category_id', e.target.value)}>{taskCats(c.catList).map(k => <option key={k.id} value={k.id}>{k.name}</option>)}</select></Field>
        <Field label="Vardiya"><select value={f.shift} onChange={e => set('shift', e.target.value)}>{Object.entries(SHIFT_SHORT).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></Field>
        <Field label="Varsayılan sorumlu" optional><select value={f.assignee} onChange={e => set('assignee', e.target.value)}><option value="">Atanmamış</option>{c.people.filter(p => p.active && canTake(p, f.allowed)).map(p => <option key={p.id} value={p.id}>{nameOf(p)}</option>)}</select></Field>
        <Field label="Varsayılan süre" optional><input type="number" min="1" value={f.due_n} onChange={e => set('due_n', e.target.value)} /></Field>
        <Field label="Süre birimi"><select value={f.due_unit} onChange={e => set('due_unit', e.target.value)}><option value="saat">saat</option><option value="gün">gün</option></select></Field>
      </div>
      <Field label="Bağlantı" optional><select value={f.link} onChange={e => set('link', e.target.value)}><option value="">Yok</option>{Object.entries(LINKLER).map(([k, l]) => <option key={k} value={k}>{l.label}</option>)}</select></Field>
      <GroupPicker value={f.allowed} onChange={v => setF(x => ({ ...x, allowed: v, assignee: canTake(c.people.find(p => p.id === x.assignee), v) ? x.assignee : '' }))} />
      <Msg>{msg}</Msg>
      <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button><button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button></div>
    </form>
  );
}
