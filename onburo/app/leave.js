'use client';
/* Off / izin talepleri: herkes kendi talebini açar; yönetici (admin / manager) onaylar veya reddeder.
   Onay, Excel'den yüklenen planı değiştirmez. */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, addDays, monday, fmtD } from '../lib/util';
import { ayniGunTalepleri, izinKisi } from '../lib/izin';
import { Field, Modal, Segmented, Msg, Loading, LoadError, Empty, toast, ask, errText, DateInput } from './ui';

const STATUS = { pending: ['Bekliyor', 'is-new'], approved: ['Onaylandı', 'is-ok'], rejected: ['Reddedildi', 'is-late'], cancelled: ['Geri çekildi', ''] };
export const covers = (r, date) => r.date_from <= date && r.date_to >= date;
const range = r => (r.date_from === r.date_to ? fmtD(r.date_from) : `${fmtD(r.date_from)} – ${fmtD(r.date_to)}`);
const dayCount = r => Math.round((Date.parse(r.date_to) - Date.parse(r.date_from)) / 864e5) + 1;

/* Son 60 günden bugüne uzanan talepler. Yönetici olmayana veritabanı yalnızca kendi taleplerini verir. */
export function useLeaves(meId, ver) {
  const [s, setS] = useState({ list: null, error: null });
  const [local, setLocal] = useState(0);
  useEffect(() => {
    let live = true;
    supabase.from('leave_requests').select('*').gte('date_to', addDays(todayStr(), -60)).order('date_from').limit(1000)
      .then(({ data, error }) => { if (live) setS(x => (error ? { list: x.list, error } : { list: data, error: null })); });
    return () => { live = false; };
  }, [meId, ver, local]);
  return { ...s, reload: () => setLocal(v => v + 1) };
}

export function LeaveTab({ c, leaves, absences, staff = [] }) {
  const { list, error, reload } = leaves;
  // Salt okunur görünüm: supervisor (shift leader değil) tüm ekipleri, bellcaptain bell & buggy ekibini görür (kural veritabanında da aynı)
  const watch = !c.isAdmin && (c.me.user_group === 'supervisor' || c.me.user_group === 'bellcaptain');
  if (!list) return error ? <LoadError error={error} onRetry={reload} /> : <Loading rows={3} />;
  return (<>
    {c.isAdmin && <ManualLeave absences={absences} staff={staff} reload={reload} />}
    {c.isAdmin && <AdminLeaves c={c} list={list} absences={absences} staff={staff} reload={reload} />}
    {watch && <AdminLeaves c={c} list={list.filter(r => r.user_id !== c.me.id)} absences={absences} staff={staff} reload={reload} readOnly />}
    <NewLeave absences={absences} reload={reload} />
    <MyLeaves list={list.filter(r => r.user_id === c.me.id)} absences={absences} reload={reload} />
  </>);
}

async function update(id, patch, done, reload) {
  const { data, error } = await supabase.from('leave_requests').update(patch).eq('id', id).select('id');
  if (error || !data?.length) toast('Kaydedilemedi: ' + (error ? errText(error) : 'talep değişmiş veya yetkiniz yok.'), { error: true });
  else toast(done);
  reload();
}

function NewLeave({ absences, reload }) {
  const empty = { code: 'OFF', date_from: '', date_to: '', note: '' };
  const [f, setF] = useState(empty); const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const submit = async e => {
    e.preventDefault(); setMsg(''); setBusy(true);
    const { error } = await supabase.from('leave_requests').insert({ ...f, date_to: f.date_to || f.date_from, note: f.note.trim() || null });
    setBusy(false);
    if (error) { setMsg(errText(error)); return; }
    setF(empty); toast('Talebiniz gönderildi.'); reload();
  };
  return (
    <form className="card" onSubmit={submit}>
      <h2>Yeni off / izin talebi</h2>
      <div className="grid">
        <Field label="Tür"><select value={f.code} onChange={e => setF({ ...f, code: e.target.value })}>{Object.values(absences).filter(a => a.code !== 'CITY' && a.code !== 'R.I').map(a => <option key={a.code} value={a.code}>{a.label}</option>)}</select></Field>
        <Field label="Başlangıç" required><DateInput min={todayStr()} value={f.date_from} onChange={e => setF({ ...f, date_from: e.target.value, date_to: f.date_to < e.target.value ? '' : f.date_to })} /></Field>
        <Field label="Bitiş" optional hint="Tek gün için boş bırakın."><DateInput min={f.date_from || todayStr()} value={f.date_to} onChange={e => setF({ ...f, date_to: e.target.value })} /></Field>
        <Field label="Açıklama" optional wide><input value={f.note} maxLength={300} onChange={e => setF({ ...f, note: e.target.value })} /></Field>
      </div>
      <Msg>{msg}</Msg>
      <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Gönderiliyor…' : 'Talep gönder'}</button></div>
    </form>
  );
}

function Row({ r, name, absences, children }) {
  const [label, cls] = STATUS[r.status];
  return (
    <li>
      {name && <b>{name}</b>}
      <span className={`pchip is-abs ${r.code === 'OFF' ? 'is-off' : ''}`} title={absences[r.code]?.label}>{r.code}</span>
      <span>{range(r)} <span className="meta">({dayCount(r)} gün)</span></span>
      <span className={`badge ${cls}`}>{label}</span>
      {r.note && <span className="meta">{r.note}</span>}
      {r.decision_note && <span className="meta">Yönetici notu: {r.decision_note}</span>}
      {children}
    </li>
  );
}

function MyLeaves({ list, absences, reload }) {
  return (
    <div className="card">
      <h2>Taleplerim</h2>
      {!list.length ? <p className="meta">Henüz talebiniz yok.</p> : (
        <ul className="planlist">
          {[...list].reverse().map(r => (
            <Row key={r.id} r={r} absences={absences}>
              {r.status === 'pending' && <button type="button" className="btn ghost sm" onClick={async () => {
                if (await ask({ title: 'Talep geri çekilsin mi?', body: range(r), confirm: 'Geri çek', danger: true })) update(r.id, { status: 'cancelled' }, 'Talep geri çekildi.', reload);
              }}>Geri çek</button>}
            </Row>
          ))}
        </ul>
      )}
    </div>
  );
}

/* Yönetici girişi: talep beklemeden doğrudan onaylı izin (ör. yıllık izin). Hesabı olmayan personel için de çalışır. */
function ManualLeave({ absences, staff, reload }) {
  const empty = { staff: '', code: 'Y.I', date_from: '', date_to: '', note: '' };
  const [f, setF] = useState(empty); const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const people = staff.filter(s => s.active).sort((a, b) => (a.department || '').localeCompare(b.department || '', 'tr') || a.full_name.localeCompare(b.full_name, 'tr'));
  const submit = async e => {
    e.preventDefault(); setMsg('');
    if (!f.staff) return setMsg('Personel seçin.');
    setBusy(true);
    const { error } = await supabase.rpc('add_manual_leave', { p_staff: f.staff, p_code: f.code, p_from: f.date_from, p_to: f.date_to || f.date_from, p_note: f.note.trim() || null });
    setBusy(false);
    if (error) { setMsg(errText(error)); return; }
    setF({ ...empty, code: f.code }); toast('İzin kaydedildi (onaylı).'); reload();
  };
  return (
    <form className="card" onSubmit={submit}>
      <h2>Personele izin gir</h2>
      <div className="grid">
        <Field label="Personel" required><select value={f.staff} onChange={e => setF({ ...f, staff: e.target.value })}><option value="">Seçin…</option>{people.map(s => <option key={s.id} value={s.id}>{s.full_name}{s.department ? ` · ${s.department}` : ''}</option>)}</select></Field>
        <Field label="Tür"><select value={f.code} onChange={e => setF({ ...f, code: e.target.value })}>{Object.values(absences).filter(a => a.code !== 'CITY').map(a => <option key={a.code} value={a.code}>{a.label}</option>)}</select></Field>
        <Field label="Başlangıç" required><DateInput value={f.date_from} onChange={e => setF({ ...f, date_from: e.target.value, date_to: f.date_to < e.target.value ? '' : f.date_to })} /></Field>
        <Field label="Bitiş" optional hint="Tek gün için boş bırakın. En fazla 60 gün."><DateInput min={f.date_from || undefined} value={f.date_to} onChange={e => setF({ ...f, date_to: e.target.value })} /></Field>
        <Field label="Açıklama" optional wide><input value={f.note} maxLength={300} onChange={e => setF({ ...f, note: e.target.value })} /></Field>
      </div>
      <Msg>{msg}</Msg>
      <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'İzni kaydet'}</button></div>
      <p className="hint">Kayıt onaylı düşer; vardiya planı taslağında sabit izin olarak kullanılır.</p>
    </form>
  );
}

function AdminLeaves({ c, list, absences, staff, reload, readOnly }) {
  const [view, setView] = useState('pending');
  const [week, setWeek] = useState(null); // null = tümü; aksi halde haftanın pazartesisi
  const [dept, setDept] = useState('');
  const [secili, setSecili] = useState(null); // "N kişi daha" tıklanan talep
  const byId = Object.fromEntries(staff.map(s => [s.id, s]));
  const byProfile = Object.fromEntries(staff.filter(s => s.profile_id).map(s => [s.profile_id, s]));
  const staffOf = r => byId[r.staff_id] || byProfile[r.user_id];
  const name = r => staffOf(r)?.full_name || c.names[r.user_id] || 'Bilinmiyor';
  const depts = [...new Set(staff.map(s => s.department).filter(Boolean))].sort((a, b) => a.localeCompare(b, 'tr'));
  const inScope = r => (!week || (r.date_from <= addDays(week, 6) && r.date_to >= week)) && (!dept || staffOf(r)?.department === dept);
  const base = list.filter(inScope);
  const shown = base.filter(r => r.status === view);
  const adVeBolum = r => [name(r), staffOf(r)?.department].filter(Boolean).join(' · ');
  const reject = async r => {
    const why = await ask({ title: `${name(r)}: talep reddedilsin mi?`, label: 'Red sebebi', input: '', confirm: 'Reddet', danger: true });
    if (why) update(r.id, { status: 'rejected', decision_note: why }, 'Talep reddedildi.', reload);
  };
  return (
    <div className="card">
      <h2>{readOnly ? 'Ekibin izin istekleri (salt okunur)' : 'Gelen talepler'}</h2>
      <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap', alignItems: 'flex-end' }}>
        <Segmented label="Dönem" value={week ? 'week' : 'all'} onChange={k => setWeek(k === 'all' ? null : monday(todayStr()))} options={[['all', 'Tümü'], ['week', 'Haftalık']]} />
        {week && (<span style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
          <button type="button" className="btn ghost sm" aria-label="Önceki hafta" onClick={() => setWeek(addDays(week, -7))}>‹</button>
          <span>{fmtD(week)} – {fmtD(addDays(week, 6))}</span>
          <button type="button" className="btn ghost sm" aria-label="Sonraki hafta" onClick={() => setWeek(addDays(week, 7))}>›</button>
        </span>)}
        <Field label="Departman"><select value={dept} onChange={e => setDept(e.target.value)}><option value="">Tüm departmanlar</option>{depts.map(d => <option key={d} value={d}>{d}</option>)}</select></Field>
      </div>
      <Segmented label="Durum" value={view} onChange={setView} options={['pending', 'approved', 'rejected'].map(k => [k, `${STATUS[k][0]} (${base.filter(r => r.status === k).length})`])} />
      {!shown.length ? <Empty title={week || dept ? 'Bu filtrede talep yok' : 'Bu durumda talep yok'} /> : (
        <ul className="planlist">
          {shown.map(r => { const other = ayniGunTalepleri(list, r); return (
            <Row key={r.id} r={r} name={name(r)} absences={absences}>
              {!!other.length && <button type="button" className="linkbtn inl" aria-haspopup="dialog" onClick={() => setSecili(r)}>Aynı günlerde {new Set(other.map(izinKisi)).size} kişi daha</button>}
              {!readOnly && r.status !== 'approved' && <button type="button" className="btn sm" onClick={() => update(r.id, { status: 'approved', decision_note: null }, 'Talep onaylandı.', reload)}>Onayla</button>}
              {!readOnly && r.status !== 'rejected' && <button type="button" className="btn ghost sm" onClick={() => reject(r)}>Reddet</button>}
            </Row>); })}
        </ul>
      )}
      {secili && (<Modal title="Aynı günlerde izin isteyenler" subtitle={`${name(secili)} · ${range(secili)}`} onClose={() => setSecili(null)}>
        <ul className="planlist">
          {ayniGunTalepleri(list, secili).map(x => <Row key={x.id} r={x} name={adVeBolum(x)} absences={absences} />)}
        </ul>
      </Modal>)}
      {!readOnly && <p className="hint">Onaylı izinler vardiya planı taslağında sabit izin olarak kullanılır; yüklenen Excel planını değiştirmez.</p>}
    </div>
  );
}
