'use client';
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, SHIFT_END, occursOn, canTake, groupTemplates, fmtD, TEAMS } from '../lib/util';
import { taskFromTemplate } from '../lib/recurrence';
import { Icon, Menu, Field, Segmented, Empty, toast, ask, errText } from './ui';
import { SHIFT_NAME, catColor, repeatText, isTrace } from './common';
import { useLoad, Loaded, PageHead } from './data';
import { TaskForm } from './taskform';

let picked = null; // "Kullan" ile seçilen hızlı şablon, yeni görev sayfasına taşınır

/* Yeni görev sayfasının üstünde: kullanıcının son açtığı 2 görev (kayıt bildirimi kaybolsa da görünür) */
function LastTasks({ c, bump }) {
  const s = useLoad(async () => {
    const { data, error } = await supabase.from('tasks').select('id,title,shift,due_date,assignee,audience,category_id')
      .eq('created_by', c.me.id).is('group_id', null).neq('status', 'cancelled').order('created_at', { ascending: false }).limit(10);
    if (error) throw error;
    return data || [];
  }, `${c.ver}.${bump}`, [c.me.id]);
  const list = s.data.filter(t => !isTrace(c, t)).slice(0, 2);
  if (!list.length) return null;
  const dept = t => (t.audience?.length ? t.audience.map(k => TEAMS[k]?.label || k).join(', ') : 'Tüm departmanlar');
  return (
    <section aria-label="Son açtığınız görevler">
      <p className="meta">Son açtığınız görevler</p>
      <div className="list">{list.map(t => (
        <div className="row" key={t.id}>
          <span className="dot" style={{ background: catColor(c.catList, t.category_id) }} />
          <div className="row-body"><div className="t">{t.title}</div>
            <div className="meta">{fmtD(t.due_date)} · {SHIFT_NAME(t.shift)} · {dept(t)} · {c.names[t.assignee] || 'Atanmamış'}</div></div>
        </div>))}
      </div>
    </section>
  );
}

export function Manage({ c, page = 'manage' }) {
  const view = { manage: 'new', presets: 'presets', rec: 'rec' }[page];
  const [use, setUse] = useState(() => { const p = page === 'manage' ? picked : null; if (p) picked = null; return p; }); const [key, setKey] = useState(0);
  const query = async q => { const { data, error } = await q; if (error) throw error; return data || []; };
  const [bumpT, setBumpT] = useState(0); const [bumpP, setBumpP] = useState(0);
  const tplS = useLoad(() => query(supabase.from('templates').select('*').eq('active', true).order('title')), `${c.ver}.${bumpT}`, []);
  const offS = useLoad(() => query(supabase.from('templates').select('*').eq('active', false).eq('kind', 'normal').order('title')), `${c.ver}.${bumpT}`, []);
  const [shiftF, setShiftF] = useState(''); const [catF, setCatF] = useState(''); const [showOff, setShowOff] = useState(false); const [resuming, setResuming] = useState(null);
  const preS = useLoad(() => query(supabase.from('task_presets').select('*').order('name')), `${c.ver}.${bumpP}`, []);
  const tpls = tplS.data; const presets = preS.data;
  const byShift = list => groupTemplates(list).filter(g => (!shiftF || g.series.some(t => t.shift === shiftF)) && (!catF || String(g.t.category_id) === catF));
  const shownTpls = byShift(tpls); const shownOff = byShift(offS.data);
  const loadP = () => setBumpP(x => x + 1);
  const stop = async S => {
    const t = S[0]; const shifts = S.map(x => SHIFT_NAME(x.shift)).join(', ');
    if (!(await ask({ title: 'Tekrarlayan görev durdurulsun mu?', body: `"${t.title}" için (${shifts}) artık yeni görev üretilmez. Daha önce oluşturulan görevler kalır.`, confirm: 'Durdur', danger: true }))) return;
    const { error } = await supabase.from('templates').update({ active: false }).in('id', S.map(x => x.id));
    if (error) { toast('Durdurulamadı: ' + errText(error), { error: true }); return; }
    toast('Tekrarlayan görev durduruldu.'); setBumpT(x => x + 1);
  };
  const resume = async S => {
    setResuming(S[0].id);
    let dropped = false, e2 = null; const today = todayStr();
    for (const t of S) {
      // Sorumlu artık uygun değilse (pasif, grubu yapamıyor, yönetim kategorisi) görev atamasız devam eder
      const p = c.people.find(x => x.id === t.assignee);
      const mgrOnly = !!c.catList.find(k => k.id === t.category_id)?.mgr_only;
      const ok = !!p && p.active && canTake(p, t.allowed_groups) && !(mgrOnly && p.role === 'receptionist');
      const drop = !!t.assignee && !ok; dropped = dropped || drop;
      const { data, error } = await supabase.from('templates').update({ active: true, ...(drop ? { assignee: null } : {}) }).eq('id', t.id).select('*').single();
      if (error) { setResuming(null); toast('Devam ettirilemedi: ' + errText(error), { error: true }); return; }
      if (occursOn(data, today)) {
        ({ error: e2 } = await supabase.from('tasks').upsert(taskFromTemplate(data, today), { onConflict: 'template_id,due_date', ignoreDuplicates: true }));
        if (e2) break;
      }
    }
    if (!e2) await supabase.rpc('apply_plan_assignments', { p_from: today, p_to: today });
    setResuming(null); setBumpT(x => x + 1); c.bump();
    if (e2) toast('Devam ettirildi, ancak bugünkü görev oluşturulamadı: ' + errText(e2), { error: true });
    else toast(`Tekrarlayan görev devam ediyor.${dropped ? ' Eski sorumlu uygun olmadığı için atama kaldırıldı.' : ''}`);
  };
  const who = id => c.names[id] || 'Atanmamış';
  const whoText = S => (S.every(x => x.assignee === S[0].assignee) ? who(S[0].assignee) : S.map(x => `${x.shift}: ${who(x.assignee)}`).join(', '));
  const shiftText = S => S.map(x => SHIFT_NAME(x.shift)).join(' + ');
  const delPreset = async p => {
    if (!(await ask({ title: 'Şablon silinsin mi?', body: `"${p.name}" şablonu silinecek.`, confirm: 'Şablonu sil', danger: true }))) return;
    const { error } = await supabase.from('task_presets').delete().eq('id', p.id);
    if (error) { toast('Silinemedi: ' + errText(error), { error: true }); return; }
    if (use && use.id === p.id) setUse(null); toast('Şablon silindi.'); loadP();
  };
  const initial = use ? { title: use.title, description: use.description, category_id: use.category_id, shift: use.shift || 'A', assignee: use.assignee, allowed_groups: use.allowed_groups,
    dmode: use.due_n ? 'rel' : 'exact', rel_n: use.due_n || 2, rel_unit: use.due_unit || 'saat' } : undefined;
  return (<>
    <PageHead page={page} />
    <div hidden={view !== 'new'}>
      {view === 'new' && <LastTasks c={c} bump={key} />}
      {presets.length > 0 && (
        <Field label="Hızlı şablondan başla" optional>
          <select className="auto" value={use ? use.id : ''} onChange={e => setUse(presets.find(p => p.id === e.target.value) || null)}>
            <option value="">Boş görev</option>{presets.map(p => <option key={p.id} value={p.id}>{p.name}</option>)}
          </select>
        </Field>
      )}
      <TaskForm key={`${key}-${use ? use.id : 'x'}`} mode="new" initial={initial} c={c} onPreset={loadP} onSaved={() => { setKey(k => k + 1); setUse(null); c.bump(); }} />
    </div>
    <div hidden={view !== 'presets'}>
      <div className="sectionbar">
        <p className="meta">Sık verdiğiniz görevleri kaydedin; "Kullan" formu doldurur, siz sorumlu ve son tarihi ayarlarsınız.</p>
        <button type="button" className="btn ghost" onClick={() => c.edit({ kind: 'preset', data: {} })}>Yeni şablon</button>
      </div>
      <Loaded s={preS}>
        {!presets.length && <Empty title="Henüz şablon yok" />}
        <div className="list">{presets.map(p => (
          <div className="row" key={p.id}>
            <span className="dot" style={{ background: catColor(c.catList, p.category_id) }} />
            <div className="row-body"><div className="t">{p.name}</div>
              <div className="meta">{p.title}{p.shift ? ` · ${SHIFT_NAME(p.shift)}` : ''}{p.due_n ? ` · Süre: ${p.due_n} ${p.due_unit}` : ''}{p.assignee ? ` · ${c.names[p.assignee] || ''}` : ''}</div></div>
            <div className="acts">
              <button type="button" className="btn ghost sm" onClick={() => { picked = p; window.location.hash = 'manage'; }}>Kullan</button>
              <Menu label={`${p.name} işlemleri`} items={[{ label: 'Düzenle', onClick: () => c.edit({ kind: 'preset', data: p }) }, { label: 'Sil', danger: true, onClick: () => delPreset(p) }]} />
            </div>
          </div>))}
        </div>
      </Loaded>
    </div>
    <div hidden={view !== 'rec'}>
      <p className="meta">Yeni bir tekrarlayan görev eklemek için "Yeni görev ekle" sayfasında "Tekrar" seçin.</p>
      <div className="toolbar"><Segmented label="Vardiya" value={shiftF} onChange={setShiftF} options={[['', 'Tümü'], ['A', 'A'], ['B', 'B'], ['C', 'C']]} />
        <select aria-label="Kategori" value={catF} onChange={e => setCatF(e.target.value)}><option value="">Tüm kategoriler</option>{c.catList.map(k => <option key={k.id} value={k.id}>{k.name}</option>)}</select></div>
      <Loaded s={tplS}>
        {!shownTpls.length && <Empty title={shiftF || catF ? 'Bu filtreye uyan tekrarlayan görev yok' : 'Tekrarlayan görev yok'} />}
        <div className="list">{shownTpls.map(({ t, series: S }) => (
          <div className="row" key={t.id}>
            <span className="dot" style={{ background: catColor(c.catList, t.category_id) }} />
            <div className="row-body"><div className="t">{t.title}{t.kind === 'cash_handover' && <span className="badge is-info">Kasa devri</span>}</div>
              <div className="meta">{shiftText(S)} · {repeatText(t)} · {t.due_after_min ? `Vardiya başladıktan ${t.due_after_min % 60 === 0 ? `${t.due_after_min / 60} sa` : `${t.due_after_min} dk`} sonra` : `Son saat: ${(t.due_time || SHIFT_END[t.shift]).slice(0, 5)}${S.some(x => x.shift === 'C') ? ' (C: ertesi gün)' : ''}`} · {whoText(S)}</div></div>
            <div className="acts">
              <button type="button" className="btn ghost sm" onClick={() => c.edit({ kind: 'tpl', data: { ...t, series: S } })}>Düzenle</button>
              <Menu label={`${t.title} işlemleri`} items={[{ label: 'Durdur', danger: true, onClick: () => stop(S) }]} />
            </div>
          </div>))}
        </div>
      </Loaded>
      <Loaded s={offS}>
        {shownOff.length > 0 && (<>
          <button type="button" className="btn ghost" aria-expanded={showOff} onClick={() => setShowOff(!showOff)}><Icon name={showOff ? 'down' : 'right'} size={16} /> Durdurulanlar ({shownOff.length})</button>
          {showOff && <div className="list">{shownOff.map(({ t, series: S }) => (
            <div className="row" key={t.id}>
              <span className="dot" style={{ background: catColor(c.catList, t.category_id) }} />
              <div className="row-body"><div className="t">{t.title}{t.kind === 'cash_handover' && <span className="badge is-info">Kasa devri</span>}</div>
                <div className="meta">{shiftText(S)} · {repeatText(t)} · {whoText(S)}</div></div>
              <div className="acts">
                <button type="button" className="btn ghost sm" disabled={resuming !== null} onClick={() => resume(S)}>{resuming === t.id ? 'Başlatılıyor…' : 'Devam ettir'}</button>
              </div>
            </div>))}
          </div>}
        </>)}
      </Loaded>
    </div>
  </>);
}
