'use client';
import { useEffect, useState, useCallback } from 'react';
import { supabase } from '../lib/supabase';
import { GROUPS } from '../lib/util';
import { BulkUsers } from './bulkusers';
import { Icon, Modal, Field, SearchBox, Msg, Empty, toast, errText } from './ui';
import { nameOf, lower, groupName } from './common';
import { PageHead } from './data';
import { useSort } from './report';

/* ---------- Kullanıcı yönetimi (yönetici) ---------- */
const userRules = 'Küçük harf (a-z), rakam, nokta, tire, alt çizgi; 3-30 karakter.';
const onlyDigits = v => v.replace(/\D/g, '');
export function Users({ c }) {
  const [ed, setEd] = useState(null); const [adding, setAdding] = useState(false); const [bulk, setBulk] = useState(false);
  const [contacts, setContacts] = useState(null); const [contactErr, setContactErr] = useState('');
  const [find, setFind] = useState('');
  const { apply, th, sort, setSort } = useSort('name');
  const token = async () => (await supabase.auth.getSession()).data.session.access_token;
  const loadContacts = useCallback(async () => {
    try {
      const r = await fetch('/api/users', { headers: { Authorization: `Bearer ${await token()}` } });
      const j = await r.json().catch(() => ({}));
      if (!r.ok) throw new Error(j.error || 'İşlem başarısız.');
      setContacts(Object.fromEntries((j.contacts || []).map(x => [x.id, x]))); setContactErr('');
    } catch (x) { setContactErr(errText(x)); }
  }, []);
  useEffect(() => { loadContacts(); }, [loadContacts]); // eslint-disable-line react-hooks/set-state-in-effect -- veri yükleme; sonuç state’e yazılır
  const call = async (method, body) => {
    if (c.preview) return 'Önizleme modunda değişiklik yapılamaz.';
    try {
      const r = await fetch('/api/users', { method, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${await token()}` }, body: JSON.stringify(body) });
      const j = await r.json().catch(() => ({})); if (r.ok) loadContacts(); return r.ok ? null : (j.error || 'İşlem başarısız.');
    } catch (x) { return errText(x); }
  };
  const q = lower(find.trim());
  const shown = apply(c.people.filter(p => !q || [p.full_name, p.username, groupName(p)].some(x => lower(x).includes(q))),
    (p, k) => (k === 'name' ? nameOf(p) || '' : k === 'username' ? p.username || '' : k === 'role' ? groupName(p) : p.active ? 'Aktif' : 'Pasif'));
  return (<>
    <PageHead page="users" sub={`${c.people.filter(p => p.active).length} aktif kullanıcı`}>
      <button type="button" className="btn ghost" onClick={() => setBulk(true)}>Toplu Kullanıcı ekle</button>
      <button type="button" className="btn" onClick={() => setAdding(true)}><Icon name="manage" size={16} />Yeni kullanıcı</button>
    </PageHead>
    {contactErr && <div className="notice is-warn" role="alert">Hatırlatma e-postaları yüklenemedi: {contactErr}</div>}
    <div className="toolbar">
      <SearchBox value={find} onChange={setFind} label="İsim, kullanıcı adı veya rol ara" />
      <div className="sortpick"><select value={sort.key} onChange={e => setSort({ key: e.target.value, dir: 1 })} aria-label="Sırala"><option value="name">İsme göre</option><option value="role">Gruba göre</option><option value="status">Duruma göre</option></select></div>
    </div>
    {!shown.length ? <Empty title="Eşleşen kullanıcı yok" action={<button type="button" className="btn ghost" onClick={() => setFind('')}>Aramayı temizle</button>} /> : (
      <table className="rtable">
        <thead><tr>{th('name', 'İsim')}{th('username', 'Kullanıcı adı')}{th('role', 'Grup')}{th('status', 'Durum')}<th><span className="sr">İşlemler</span></th></tr></thead>
        <tbody>{shown.map(p => (
          <tr key={p.id}>
            <td className="lead">{p.full_name || '—'}</td>
            <td data-label="Kullanıcı adı">{p.username || <span className="meta">tanımsız</span>}</td>
            <td data-label="Grup">{groupName(p)}</td>
            <td data-label="Durum"><span className={`badge ${p.active ? 'is-ok' : ''}`}>{p.active ? 'Aktif' : 'Pasif'}</span></td>
            <td className="n act"><button type="button" className="btn ghost sm" aria-label={`Düzenle: ${nameOf(p)}`} onClick={() => setEd(p)}>Düzenle</button></td>
          </tr>))}</tbody>
      </table>
    )}
    {adding && (
      <Modal title="Yeni kullanıcı ekle" onClose={() => setAdding(false)}>
        <NewUser call={call} onCancel={() => setAdding(false)} onDone={() => { setAdding(false); toast('Kullanıcı eklendi.'); c.reloadPeople(); }} />
      </Modal>
    )}
    {bulk && (
      <Modal title="Toplu kullanıcı ekle" onClose={() => setBulk(false)}>
        <BulkUsers people={c.people} call={call} onAdded={c.reloadPeople} onClose={() => setBulk(false)} />
      </Modal>
    )}
    {ed && (
      <Modal key={ed.id} title={`Düzenle: ${nameOf(ed)}`} onClose={() => setEd(null)}>
        <EditUser user={ed} contacts={contacts} call={call} onCancel={() => setEd(null)} onDone={() => { setEd(null); toast('Kullanıcı güncellendi.'); c.reloadPeople(); }} />
      </Modal>
    )}
  </>);
}
const GroupFields = ({ v, set }) => {
  return (<>
    <Field label="Kullanıcı grubu"><select value={v.user_group} onChange={e => set({ ...v, user_group: e.target.value })}>{Object.entries(GROUPS).map(([k, g]) => <option key={k} value={k}>{g.label}</option>)}</select></Field>
  </>);
};
function NewUser({ call, onDone, onCancel }) {
  const [f, setF] = useState({ full_name: '', username: '', pin: '', user_group: 'receptionist', notify_email: '' });
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const add = async e => { e.preventDefault(); setMsg(''); setBusy(true);
    const err = await call('POST', { ...f, group: f.user_group }); setBusy(false); if (err) setMsg(err); else onDone(); };
  return (
    <form onSubmit={add}>
      <div className="grid">
        <Field label="İsim" required><input value={f.full_name} onChange={e => setF({ ...f, full_name: e.target.value })} data-autofocus autoComplete="off" /></Field>
        <Field label="Kullanıcı adı" required hint={userRules}><input value={f.username} onChange={e => setF({ ...f, username: e.target.value.toLowerCase() })} placeholder="örn. ayse.k" autoComplete="off" autoCapitalize="none" /></Field>
        <Field label="PIN" required hint="4-6 rakam."><input inputMode="numeric" maxLength={6} value={f.pin} onChange={e => setF({ ...f, pin: onlyDigits(e.target.value) })} autoComplete="off" /></Field>
        <GroupFields v={f} set={setF} />
        <Field label="Hatırlatma e-postası" optional wide><input type="email" value={f.notify_email} onChange={e => setF({ ...f, notify_email: e.target.value })} /></Field>
      </div>
      <Msg>{msg}</Msg>
      <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Ekleniyor…' : 'Kullanıcıyı ekle'}</button><button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button></div>
    </form>
  );
}
function EditUser({ user, contacts, call, onDone, onCancel }) {
  // E-posta listesi yüklenemediyse alan kapalıdır ve gönderilmez (kayıtlı adres silinmesin)
  const [known] = useState(contacts !== null);
  const [ed, setEd] = useState({ ...user, notify_email: contacts?.[user.id]?.notify_email || '', pin: '' });
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const save = async e => {
    e.preventDefault(); setMsg(''); setBusy(true);
    const b = { id: ed.id, full_name: ed.full_name, group: ed.user_group, active: ed.active };
    if (known) b.notify_email = ed.notify_email || '';
    if (ed.username) b.username = ed.username; if (ed.pin) b.pin = ed.pin;
    const err = await call('PATCH', b); setBusy(false); if (err) setMsg(err); else onDone();
  };
  return (
    <form onSubmit={save}>
      <div className="grid">
        <Field label="İsim" required><input value={ed.full_name || ''} onChange={e => setEd({ ...ed, full_name: e.target.value })} /></Field>
        <Field label="Kullanıcı adı" hint={userRules}><input value={ed.username || ''} onChange={e => setEd({ ...ed, username: e.target.value.toLowerCase() })} placeholder="örn. ayse.k" autoCapitalize="none" autoComplete="off" /></Field>
        <Field label="Yeni PIN" optional hint="4-6 rakam. Boş bırakılırsa değişmez."><input inputMode="numeric" maxLength={6} value={ed.pin} onChange={e => setEd({ ...ed, pin: onlyDigits(e.target.value) })} autoComplete="off" /></Field>
        <GroupFields v={ed} set={setEd} />
        <Field label="Hatırlatma e-postası" optional hint={known ? undefined : 'Mevcut adres yüklenemediği için değiştirilemez.'}><input type="email" value={ed.notify_email} disabled={!known} onChange={e => setEd({ ...ed, notify_email: e.target.value })} /></Field>
        <Field label="Durum"><select value={ed.active ? '1' : '0'} onChange={e => setEd({ ...ed, active: e.target.value === '1' })}><option value="1">Aktif</option><option value="0">Pasif (giriş yapamaz)</option></select></Field>
        <p className="meta">Bağlı personel kartı varsa birlikte değişir: pasif = ayrıldı.</p>
      </div>
      <Msg>{msg}</Msg>
      <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button><button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button></div>
    </form>
  );
}
