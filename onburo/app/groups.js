'use client';
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, fmtD } from '../lib/util';
import { readBeo, beoKey } from '../lib/beo';
import { Modal, Menu, Field, Msg, Loading, LoadError, Empty, toast, ask, errText, useModalClean } from './ui';

const WHEN = { arrival: 'İlk giriş günü', daily: 'Her gün (girişten çıkışın bir gün öncesine)', departure: 'Son çıkış günü' };
const SHIFT_LBL = { A: 'A Vardiyası', B: 'B Vardiyası', C: 'C Vardiyası (gece)' };

const statusOf = (g, today) => {
  if (g.status === 'cancelled') return ['İptal', 3];
  if (g.departure < today) return ['Tamamlandı', 2];
  if (g.arrival > today) return ['Yaklaşıyor', 0];
  return ['Konaklıyor', 0];
};

/* Gruplar sekmesi. Tasks ve Head page.js'te tanımlıdır (döngüsel içe aktarımı önler) */
export function GroupsScreen({ c, Tasks, Head }) {
  const today = todayStr();
  const canAdd = c.can('gruplar', 'add'); const canEdit = c.can('gruplar', 'edit'); const canDel = c.can('gruplar', 'delete');
  const [groups, setGroups] = useState([]); const [loaded, setLoaded] = useState(false);
  const [form, setForm] = useState(null); const [openId, setOpenId] = useState(null); const [pdfOpen, setPdfOpen] = useState(false);
  const [showOld, setShowOld] = useState(false); const [rulesOpen, setRulesOpen] = useState(false);
  const [loadErr, setLoadErr] = useState(null); const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    let live = true;
    supabase.from('beo_groups').select('*').order('arrival', { ascending: false }).limit(500)
      .then(({ data, error }) => { if (!live) return; setLoadErr(error); if (!error) { setGroups(data || []); setLoaded(true); } });
    return () => { live = false; };
  }, [c.ver, attempt]);

  const fail = (what, error) => toast(`${what}: ${errText(error)}`, { error: true });
  const regen = async id => {
    const { data, error } = await supabase.rpc('generate_group_tasks', { gid: id });
    if (error) { fail('Görevler üretilemedi', error); return null; }
    c.bump(); return data ?? 0;
  };
  const refresh = async g => { if ((await regen(g.id)) !== null) toast(`"${g.name}" görevleri yenilendi.`); };
  const setStatus = async (g, status) => {
    if (status === 'cancelled' && !(await ask({ title: 'Grup iptal edilsin mi?', body: `"${g.name}" iptal edilir ve açık grup görevleri de iptal edilir.`, confirm: 'Grubu iptal et', danger: true }))) return;
    const { error } = await supabase.from('beo_groups').update({ status }).eq('id', g.id);
    if (error) { fail('Kaydedilemedi', error); return; }
    if ((await regen(g.id)) !== null) toast(status === 'cancelled' ? 'Grup iptal edildi.' : 'Grup yeniden açıldı.');
  };

  const visible = groups.filter(g => showOld || statusOf(g, today)[1] < 2)
    .sort((a, b) => (a.arrival < b.arrival ? -1 : 1) * (showOld ? -1 : 1));

  return (<>
    <Head page="groups" title="Grup Operasyonları">
      {c.isMgr && <button type="button" className="btn ghost" onClick={() => setRulesOpen(true)}>Grup görev kuralları</button>}
      {canAdd && <button type="button" className="btn ghost" onClick={() => setPdfOpen(true)}>PDF'den ekle</button>}
      {canAdd && <button type="button" className="btn" onClick={() => setForm({})}>+ Grup ekle</button>}
    </Head>
    <div className="toolbar">
      <label className="toggle"><input type="checkbox" checked={showOld} onChange={e => setShowOld(e.target.checked)} />Geçmiş ve iptal edilenleri göster</label>
    </div>
    {!loaded && !loadErr && <Loading rows={2} />}
    {loadErr && <LoadError error={loadErr} onRetry={() => { setLoadErr(null); setAttempt(a => a + 1); }} />}
    {loaded && !visible.length && <Empty title="Gösterilecek grup yok">{canAdd ? 'Yeni bir grup ekleyebilir veya geçmiş grupları açabilirsiniz.' : undefined}</Empty>}
    {visible.map(g => {
      const [st, rank] = statusOf(g, today); const open = openId === g.id;
      return (
        <article className="card group" key={g.id}>
          <div className="group-head">
            <div>
              <h2>{g.name} <span className={`badge ${st === 'Konaklıyor' ? 'is-ok' : rank === 0 ? 'is-info' : ''}`}>{st}</span></h2>
              <div className="meta">{fmtD(g.arrival)} giriş → {fmtD(g.departure)} çıkış</div>
            </div>
            {(c.isMgr || canEdit || canDel) && <div className="acts">
              {c.isMgr && <button type="button" className="btn ghost sm" aria-expanded={open} onClick={() => setOpenId(open ? null : g.id)}>{open ? 'Görevleri gizle' : 'Görevleri göster'}</button>}
              {g.status === 'cancelled'
                ? canDel && <button type="button" className="btn ghost sm" onClick={() => setStatus(g, 'active')}>Yeniden aç</button>
                : (canEdit || canDel) && <Menu label={`${g.name} işlemleri`} items={[
                    canEdit && g.status === 'active' && { label: 'Düzenle', onClick: () => setForm(g) },
                    canEdit && g.status === 'active' && { label: 'Görevleri yenile', onClick: () => refresh(g) },
                    canDel && g.status === 'active' && { label: 'Grubu iptal et', danger: true, onClick: () => setStatus(g, 'cancelled') },
                  ]} />}
            </div>}
          </div>
          <Details g={g} />
          <WristNote g={g} readOnly={!canEdit} onSaved={() => { toast('Bileklik ve not kaydedildi.'); c.bump(); }} />
          {open && c.isMgr && <div className="group-tasks"><Tasks g={g} base={c} /></div>}
        </article>
      );
    })}
    {form && (form.id ? canEdit : canAdd) && (
      <Modal title={form.id ? 'Grubu düzenle' : 'Yeni grup'} onClose={() => setForm(null)}>
        <GroupForm initial={form} onCancel={() => setForm(null)} onDone={async id => { setForm(null); if ((await regen(id)) !== null) toast('Grup kaydedildi, görevler üretildi.'); }} />
      </Modal>
    )}
    {pdfOpen && canAdd && (
      <Modal title="PDF'den grup ekle" subtitle="Bilgileri kontrol edip düzenleyin; kaydetmeden hiçbir şey oluşturulmaz." onClose={() => setPdfOpen(false)}>
        <PdfImport groups={groups} onCancel={() => setPdfOpen(false)} onDone={async id => { setPdfOpen(false); if ((await regen(id)) !== null) toast('Grup kaydedildi, görevler üretildi.'); }} />
      </Modal>
    )}
    {rulesOpen && c.isMgr && (
      <Modal title="Grup görev kuralları" subtitle={'Her yeni grup için bu kurallardan görev üretilir. Görev adı "Grup adı: kural başlığı" olur.'} onClose={() => setRulesOpen(false)}>
        <RulesEditor c={c} groups={groups} regen={regen} />
      </Modal>
    )}
  </>);
}

const MEAL = { agency: 'Ekstra yemekleri acente karşılar', guest: 'Ekstra yemekleri misafir öder' };
function Details({ g }) {
  const rows = [
    [(g.rooms != null || g.pax != null) && 'Oda / kişi', `${g.rooms ?? '—'} oda · ${g.pax ?? '—'} kişi`],
    [(g.sector || g.company) && 'Sektör / firma', [g.sector, g.company].filter(Boolean).join(' · ')],
    [(g.agency || g.agency_contact_name || g.agency_contact) && 'Acente', [g.agency, g.agency_contact_name, g.agency_contact].filter(Boolean).join(' · ')],
    ['Toplantı', g.has_meeting ? 'Var' : 'Yok'],
    [g.meal_payer && 'Yemek', MEAL[g.meal_payer]],
    [g.events && 'Etkinlikler', <span key="etkinlik" style={{ whiteSpace: 'pre-line' }}>{g.events}</span>],
  ].filter(([k]) => k);
  return (
    <dl className="facts">
      {rows.map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}
    </dl>
  );
}

/* BEO PDF'i okunur, grup formu dolu açılır; istenirse mevcut grup güncellenir */
function PdfImport({ groups, onDone, onCancel }) {
  const [data, setData] = useState(null); const [target, setTarget] = useState('');
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const pick = async e => {
    const file = e.target.files?.[0];
    if (!file) return;
    setMsg(''); setData(null); setBusy(true);
    try {
      const d = await readBeo(file);
      // Aynı acenteden aynı tarihlerde birden çok grup olabilir: eşleşme için grup adı da aynı olmalı
      const same = groups.find(g => g.status === 'active' && g.arrival === d.arrival && g.departure === d.departure
        && beoKey(g.agency) === beoKey(d.agency) && beoKey(g.name) === beoKey(d.name));
      setTarget(same?.id || ''); setData({ ...d, seq: file.name + file.lastModified });
    } catch (err) {
      setMsg('PDF okunamadı: ' + errText(err));
    }
    setBusy(false);
  };
  const old = groups.find(g => g.id === target);
  const initial = () => {
    const { seq, ...d } = data;
    if (!old) return d;
    // Güncellemede PDF'de boş kalan alanlar korunur; mevcut not silinmez
    const filled = Object.fromEntries(Object.entries(d).filter(([, v]) => v !== '' && v !== false));
    const note = !old.note || d.note.includes(old.note) ? d.note : old.note.includes(d.note) ? old.note : `${old.note}\n${d.note}`;
    return { ...old, ...filled, note };
  };
  return (<>
    <Field label="BEO dosyası (.pdf)"><input type="file" accept=".pdf,application/pdf" onChange={pick} disabled={busy} data-autofocus /></Field>
    <Msg>{msg}</Msg>
    {busy && <Loading rows={2} />}
    {data && (<>
      <Field label="Kayıt" hint="Bu grup daha önce girildiyse listeden seçip güncelleyin.">
        <select value={target} onChange={e => setTarget(e.target.value)}>
          <option value="">Yeni grup oluştur</option>
          {groups.filter(g => g.status === 'active').map(g => <option key={g.id} value={g.id}>Mevcut grubu güncelle: {g.name} ({fmtD(g.arrival)} – {fmtD(g.departure)})</option>)}
        </select>
      </Field>
      <GroupForm key={`${data.seq}-${target}`} initial={initial()} onDone={onDone} onCancel={onCancel} />
    </>)}
  </>);
}

/* Bileklik rengi ve not: resepsiyonistler de güncelleyebilir */
function WristNote({ g, onSaved, readOnly }) {
  const [w, setW] = useState(g.wristband || ''); const [n, setN] = useState(g.note || '');
  const [seen, setSeen] = useState([g.wristband, g.note]); // kayıt dışarıdan değişirse alanlar yenilenir
  if (seen[0] !== g.wristband || seen[1] !== g.note) { setSeen([g.wristband, g.note]); setW(g.wristband || ''); setN(g.note || ''); }
  const dirty = w !== (g.wristband || '') || n !== (g.note || '');
  const save = async e => {
    e.preventDefault();
    const { error } = await supabase.from('beo_groups').update({ wristband: w.trim() || null, note: n.trim() || null }).eq('id', g.id);
    if (error) toast('Kaydedilemedi: ' + errText(error), { error: true }); else onSaved();
  };
  if (readOnly) return (g.wristband || g.note) ? <div className="meta" style={{ marginTop: 6 }}>{g.wristband && <span><b>Bileklik:</b> {g.wristband}</span>}{g.wristband && g.note && ' · '}{g.note && <span style={{ whiteSpace: 'pre-line' }}><b>Not:</b> {g.note}</span>}</div> : null;
  return (
    <form className="wrist" onSubmit={save}>
      <Field label="Bileklik rengi"><input value={w} onChange={e => setW(e.target.value)} /></Field>
      <Field label="Not" wide><textarea value={n} onChange={e => setN(e.target.value)} /></Field>
      {dirty && <button className="btn sm">Kaydet</button>}
    </form>
  );
}

function GroupForm({ initial, onDone, onCancel }) {
  const edit = !!initial.id;
  const [f, setF] = useState({ name: initial.name || '', rooms: initial.rooms ?? '', pax: initial.pax ?? '', sector: initial.sector || '', company: initial.company || '', agency: initial.agency || '', agency_contact_name: initial.agency_contact_name || '', agency_contact: initial.agency_contact || '', has_meeting: !!initial.has_meeting, meal_payer: initial.meal_payer || '', events: initial.events || '', arrival: initial.arrival || '', departure: initial.departure || '', wristband: initial.wristband || '', note: initial.note || '' });
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const set = k => e => setF({ ...f, [k]: e.target.value });
  const save = async e => {
    e.preventDefault(); setMsg('');
    if (!f.name.trim()) { setMsg('Grup adı gerekli.'); return; }
    if (!f.arrival || !f.departure) { setMsg('Giriş ve çıkış tarihini girin.'); return; }
    if (f.departure < f.arrival) { setMsg('Çıkış tarihi girişten önce olamaz.'); return; }
    const num = v => (v === '' ? null : Number(v));
    if ([f.rooms, f.pax].some(v => v !== '' && !(Number(v) >= 0))) { setMsg('Oda ve kişi sayısı 0 veya daha büyük olmalı.'); return; }
    setBusy(true);
    const t = v => v.trim() || null;
    const row = { rooms: num(f.rooms), pax: num(f.pax), sector: t(f.sector), company: t(f.company), agency: t(f.agency), agency_contact_name: t(f.agency_contact_name), agency_contact: t(f.agency_contact),
      has_meeting: f.has_meeting, meal_payer: f.meal_payer || null, events: t(f.events),
      name: f.name.trim(), arrival: f.arrival, departure: f.departure, wristband: f.wristband.trim() || null, note: f.note.trim() || null };
    const r = edit ? await supabase.from('beo_groups').update(row).eq('id', initial.id).select('id').single()
                   : await supabase.from('beo_groups').insert(row).select('id').single();
    setBusy(false);
    if (r.error) { setMsg('Kaydedilemedi: ' + errText(r.error)); return; }
    onDone(r.data.id);
  };
  const text = (k, label, props = {}) => <Field label={label} {...(props.field || {})}><input value={f[k]} onChange={set(k)} {...(props.input || {})} /></Field>;
  return (
    <form onSubmit={save}>
      <fieldset>
        <legend>Grup ve tarihler</legend>
        {text('name', 'Grup adı', { field: { required: true }, input: { 'data-autofocus': true } })}
        <div className="grid">
          {text('arrival', 'İlk misafir giriş günü', { field: { required: true }, input: { type: 'date' } })}
          {text('departure', 'Son misafir çıkış günü', { field: { required: true }, input: { type: 'date', min: f.arrival || undefined } })}
          {text('rooms', 'Oda sayısı', { input: { type: 'number', min: 0, inputMode: 'numeric' } })}
          {text('pax', 'Kişi sayısı', { input: { type: 'number', min: 0, inputMode: 'numeric' } })}
        </div>
      </fieldset>
      <fieldset>
        <legend>Firma ve acente</legend>
        <div className="grid">
          {text('company', 'Firma adı')}
          {text('sector', 'İlgili sektör')}
          {text('agency', 'Acente')}
          {text('agency_contact_name', 'Acente yetkilisi')}
          {text('agency_contact', 'Acente iletişim', { field: { hint: 'Telefon veya e-posta.' } })}
        </div>
      </fieldset>
      <fieldset>
        <legend>Hizmet ve notlar</legend>
        <div className="grid">
          <Field label="Toplantı"><select value={f.has_meeting ? '1' : ''} onChange={e => setF({ ...f, has_meeting: e.target.value === '1' })}><option value="">Yok</option><option value="1">Var</option></select></Field>
          <Field label="Ekstra yemekler"><select value={f.meal_payer} onChange={set('meal_payer')}><option value="">Belirtilmedi</option><option value="agency">Acente karşılar</option><option value="guest">Misafir öder</option></select></Field>
          <Field label="Etkinlikler" hint="Gala, konser, bar gecesi…"><textarea value={f.events} onChange={set('events')} /></Field>
          {text('wristband', 'Bileklik rengi')}
        </div>
        <Field label="Notlar"><textarea rows={6} value={f.note} onChange={set('note')} /></Field>
      </fieldset>
      {edit && <div className="notice">Tarihler değişirse gerekmeyen açık görevler silinir, yenileri eklenir. Tamamlanan görevler korunur.</div>}
      <Msg>{msg}</Msg>
      <div className="actions">
        <button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Kaydet ve görevleri üret'}</button>
        <button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button>
      </div>
    </form>
  );
}

/* Hangi görev, ne zaman, hangi vardiya, kime — yönetici düzenler */
function RulesEditor({ c, groups, regen }) {
  const [rules, setRules] = useState([]); const [loaded, setLoaded] = useState(false);
  const [msg, setMsg] = useState(null); // { text, ok }
  const [changed, setChanged] = useState([]); const [busy, setBusy] = useState(false); // kaydedilmemiş kural kimlikleri
  const clean = useModalClean();
  const say = (text, ok) => setMsg({ text, ok });
  // Yeniden yüklerken henüz kaydedilmemiş satırlardaki yazılanlar korunur
  const load = () => supabase.from('group_rules').select('*').order('sort').then(({ data, error }) => {
    if (error) { say('Kurallar yüklenemedi: ' + errText(error)); return; }
    setRules(old => (data || []).map(r => (changed.includes(r.id) && old.find(x => x.id === r.id)) || r)); setLoaded(true);
  });
  useEffect(() => { load(); }, []); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => { if (!changed.length) clean(); }, [changed, rules, clean]);
  const upd = (id, f) => { setRules(rs => rs.map(r => (r.id === id ? { ...r, ...f } : r))); setChanged(x => (x.includes(id) ? x : [...x, id])); };
  const save = async r => {
    if (!r.title.trim()) { say('Kural başlığı gerekli.'); return; }
    const { error } = await supabase.from('group_rules').update({ title: r.title.trim(), when_type: r.when_type, offset_days: Number(r.offset_days) || 0, shift: r.shift, assignee: r.assignee || null, active: r.active, sort: r.sort }).eq('id', r.id);
    if (error) { say('Kaydedilemedi: ' + errText(error)); return; }
    setChanged(x => x.filter(id => id !== r.id));
    say('Kaydedildi. Mevcut gruplara uygulamak için "Tüm aktif gruplara uygula"ya basın.', true);
  };
  const del = async r => {
    if (!(await ask({ title: 'Kural silinsin mi?', body: 'Bu kuraldan daha önce üretilmiş görevler kalır.', confirm: 'Kuralı sil', danger: true }))) return;
    const { error } = await supabase.from('group_rules').delete().eq('id', r.id);
    if (error) say('Silinemedi: ' + errText(error)); else { setChanged(x => x.filter(id => id !== r.id)); load(); }
  };
  const add = async () => {
    const { error } = await supabase.from('group_rules').insert({ title: 'Yeni görev', when_type: 'arrival', sort: (rules.at(-1)?.sort || 0) + 1 });
    if (error) say('Eklenemedi: ' + errText(error)); else load();
  };
  const applyAll = async () => {
    setBusy(true);
    for (const g of groups.filter(x => x.status === 'active' && x.departure >= todayStr())) { if ((await regen(g.id)) === null) { setBusy(false); return; } }
    setBusy(false); say('Aktif gruplara uygulandı.', true);
  };
  const staff = c.people.filter(p => p.active && p.role !== 'receptionist'); // grup görevleri yalnızca yönetime görünür
  return (<>
    {!loaded && !msg && <Loading rows={2} />}
    {rules.map(r => (
      <div className="rule" key={r.id}>
        <Field label="Görev başlığı"><input value={r.title} onChange={e => upd(r.id, { title: e.target.value })} /></Field>
        <div className="grid">
          <Field label="Ne zaman"><select value={r.when_type} onChange={e => upd(r.id, { when_type: e.target.value })}>{Object.entries(WHEN).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></Field>
          {r.when_type !== 'daily' && <Field label="Gün farkı"><input type="number" value={r.offset_days} onChange={e => upd(r.id, { offset_days: e.target.value })} /></Field>}
          <Field label="Vardiya"><select value={r.shift} onChange={e => upd(r.id, { shift: e.target.value })}>{Object.entries(SHIFT_LBL).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></Field>
          <Field label="Sorumlu"><select value={r.assignee || ''} onChange={e => upd(r.id, { assignee: e.target.value })}><option value="">Atanmamış</option>{staff.map(p => <option key={p.id} value={p.id}>{p.full_name || p.username}</option>)}</select></Field>
        </div>
        <div className="inline wrap">
          <label className="toggle"><input type="checkbox" checked={r.active} onChange={e => upd(r.id, { active: e.target.checked })} />Aktif</label>
          <button type="button" className={`btn sm push ${changed.includes(r.id) ? '' : 'ghost'}`} onClick={() => save(r)}>Kaydet</button>
          <button type="button" className="btn danger sm" onClick={() => del(r)}>Sil</button>
        </div>
      </div>
    ))}
    {msg && <Msg ok={msg.ok}>{msg.text}</Msg>}
    <div className="actions">
      <button type="button" className="btn ghost" onClick={add}>+ Kural ekle</button>
      <button type="button" className="btn ghost push" disabled={busy} onClick={applyAll}>{busy ? 'Uygulanıyor…' : 'Tüm aktif gruplara uygula'}</button>
    </div>
  </>);
}
