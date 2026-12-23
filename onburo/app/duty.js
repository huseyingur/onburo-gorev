'use client';
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { opDayStr, addDays, fmtD, fmtDT } from '../lib/util';
import { nowShift } from './handover';
import { useLoad } from './data';
import { sysNotify } from './notify';
import { AssignSelect } from './assignselect';
import { Modal, Field, Msg, toast, ask, errText } from './ui';

/* Vardiya kanal sorumluluğu (WhatsApp grupları ve e-posta). Görev değildir: tik yok, rapora sayılmaz.
   Atamayı veritabanı yapar (apply_channel_assignments / claim_channel, v48). */
const KINDS = { whatsapp: 'WhatsApp', mail: 'E-posta' };
const ORDER = { A: 0, B: 1, C: 2 };
const ended = (date, shift) => date < opDayStr() || (date === opDayStr() && ORDER[shift] < ORDER[nowShift()]);

// Canlı kayıt (duty_log): kanalım başkasına geçtiyse bildir (yalnızca uygulama açıkken)
export async function notifyDuty(l, meId) {
  if (l.from_user !== meId || l.to_user === meId) return;
  const [ch, to] = await Promise.all([
    supabase.from('duty_channels').select('name').eq('id', l.channel_id).maybeSingle(),
    l.to_user ? supabase.from('profiles').select('full_name').eq('id', l.to_user).maybeSingle() : { data: null }
  ]);
  const body = l.to_user ? `Artık ${to.data?.full_name || 'başka biri'} takip ediyor.` : 'Kanalın sorumlusu kalmadı.';
  sysNotify(`${ch.data?.name || 'Kanal'} sizden alındı`, body, `duty-${l.id}`, 'shift');
}

export const DUTY_GROUPS = ['receptionist', 'santralist', 'supervisor', 'shift_leader'];

// Ad(lar) üst satırda, soyadı alt satırda
const nameLines = full => { const p = full.trim().split(/\s+/); return p.length > 1 ? [p.slice(0, -1).join(' '), p[p.length - 1]] : p; };

export function DutyCard({ c, date = opDayStr(), shift, editable }) {
  const sh = shift || (date === opDayStr() ? nowShift() : 'A');
  const show = c.isMgr || DUTY_GROUPS.includes(c.me.user_group);
  const [manage, setManage] = useState(false);
  const s = useLoad(async () => {
    if (!show) return null;
    // Açılışta dağıtımı güncelle (plan / kanal değişmiş olabilir). Yalnızca değişen satırlar yazılır.
    if (date >= opDayStr() && date <= addDays(opDayStr(), 14)) {
      const { error } = await supabase.rpc('apply_channel_assignments', { p_from: date, p_to: date });
      if (error) throw error;
    }
    const rs = await Promise.all([
      supabase.from('duty_channels').select('*').order('sort').order('name'),
      supabase.from('duty_assignments').select('*').eq('duty_date', date).eq('shift', sh),
      supabase.from('duty_log').select('*').eq('duty_date', date).eq('shift', sh).order('at', { ascending: false }).limit(30)
    ]);
    const bad = rs.find(r => r.error);
    if (bad) throw bad.error;
    const [all, rows, log] = rs.map(r => r.data || []);
    let pool = [];
    if (c.isMgr) {
      const p = await supabase.rpc('duty_candidates', { p_date: date, p_shift: sh });
      if (p.error) throw p.error;
      pool = p.data || [];
    }
    return { all, channels: all.filter(x => !x.deleted), rows, log, pool };
  }, c.ver, [date, sh, show], null);

  if (!show) return null;
  if (s.error && !s.ok) return <div className="notice is-warn" role="alert">İletişim sorumluları yüklenemedi: {errText(s.error)} <button type="button" className="btn ghost sm" onClick={s.retry}>Tekrar dene</button></div>;
  if (!s.data) return null;
  const { all, channels, rows, log, pool } = s.data;
  const active = channels.filter(x => x.active).sort((a, b) => b.weight - a.weight);
  if (!active.length && !c.isMgr) return null;

  const by = Object.fromEntries(rows.map(r => [r.channel_id, r]));
  // Kendi kanallarım en üstte; her iki grupta da ağır olan önce
  const mineFirst = x => (by[x.id]?.user_id === c.me.id ? 0 : 1);
  active.sort((a, b) => mineFirst(a) - mineFirst(b)); // sıralama kararlı: ağırlık sırası korunur
  const canClaim = !c.preview && DUTY_GROUPS.includes(c.me.user_group) && !ended(date, sh);
  const who = id => (id ? c.names[id] || '—' : 'sorumlusu yok');
  const empty = active.filter(x => !by[x.id]?.user_id).length;

  const canAssign = c.isMgr && !c.preview && !ended(date, sh);
  const assign = async (ch, user) => {
    const { error } = await supabase.rpc('assign_channel', { p_channel: ch.id, p_date: date, p_shift: sh, p_user: user || null });
    if (error) { toast(errText(error), { error: true }); return; }
    toast('Sorumlu güncellendi.');
    c.bump();
  };
  const claim = async ch => {
    const { error } = await supabase.rpc('claim_channel', { p_channel: ch.id, p_date: date, p_shift: sh });
    if (error) { toast(errText(error), { error: true }); return; }
    toast(`${ch.name} artık sizde.`);
    c.bump();
  };

  return (
    <section className="card duty">
      <div className="duty-head">
        <div>
          <h2>İletişim sorumluları</h2>
          <div className="meta">{fmtD(date)} · {sh} vardiyası{empty > 0 && ` · ${empty} kanal sorumlusuz`}</div>
        </div>
        {editable && c.isMgr && !c.preview && <button type="button" className="btn ghost sm" onClick={() => setManage(true)}>Kanalları düzenle</button>}
      </div>
      {!active.length && <p className="meta">Henüz kanal yok. Kanallar “İletişim sorumluları” sayfasından eklenir.</p>}
      <ul className="duty-list">
        {active.map(ch => {
          const owner = by[ch.id]?.user_id; const mine = owner === c.me.id;
          return (
            <li key={ch.id} className={mine ? 'is-mine' : undefined}>
              <span className="duty-name"><b>{ch.name}</b><span className="meta">{KINDS[ch.kind]}{c.isMgr && ` · ağırlık ${ch.weight}`}</span></span>
              {owner
                ? <span className="duty-who">{nameLines(who(owner)).map(n => <span key={n}>{n}</span>)}{mine && <span className="badge is-info">Sizde</span>}</span>
                : <span className="badge is-urgent">Sorumlusu yok</span>}
              {canAssign && (
                <span className="inline push"><AssignSelect className="auto" aria-label={`${ch.name} sorumlusunu değiştir`} value="" onAssign={v => assign(ch, v === 'auto' ? null : v)}>
                  <option value="" disabled>Değiştir…</option>
                  {pool.filter(id => id !== owner).map(id => <option key={id} value={id}>{who(id)}</option>)}
                  <option value="auto">Otomatik atamaya bırak</option>
                </AssignSelect></span>
              )}
              {canClaim && !owner && <button type="button" className="btn ghost sm" onClick={() => claim(ch)}>Sorumlu ol</button>}
            </li>
          );
        })}
      </ul>
      {log.length > 0 && (
        <details className="duty-log">
          <summary>Değişiklikler ({log.length})</summary>
          {log.map(l => <div key={l.id} className="meta">{fmtDT(l.at)} · {all.find(x => x.id === l.channel_id)?.name}: {who(l.from_user)} → {who(l.to_user)}{{ self: ' (sorumlu oldu)', manual: ' (yönetici)' }[l.source] || ' (sistem)'}</div>)}
        </details>
      )}
      {manage && <ChannelsModal channels={channels} onSaved={c.bump} onClose={() => setManage(false)} />}
    </section>
  );
}

function ChannelsModal({ channels, onSaved, onClose }) {
  const [edit, setEdit] = useState(null); // düzenlenen ya da yeni kanal
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const set = (k, v) => setEdit(e => ({ ...e, [k]: v }));
  const save = async ev => {
    ev.preventDefault(); setMsg(''); setBusy(true);
    const row = { name: edit.name.trim(), kind: edit.kind, weight: Number(edit.weight), active: edit.active };
    if (!row.name) { setMsg('Kanal adı girin.'); setBusy(false); return; }
    const q = edit.id ? supabase.from('duty_channels').update(row).eq('id', edit.id) : supabase.from('duty_channels').insert(row);
    const { data, error } = await q.select('id');
    setBusy(false);
    if (error) { setMsg(errText(error)); return; }
    if (!data?.length) { setMsg('Kaydedilemedi: yetkiniz yok.'); return; }
    toast('Kanal kaydedildi.'); setEdit(null); onSaved();
  };
  const remove = async ch => {
    if (!(await ask({ title: `${ch.name} silinsin mi?`, body: 'Kanal listeden kalkar. Geçmiş kayıtları saklanır.', confirm: 'Sil', danger: true }))) return;
    const { data, error } = await supabase.from('duty_channels').update({ deleted: true, active: false }).eq('id', ch.id).select('id');
    if (error || !data?.length) { toast(error ? errText(error) : 'Silinemedi: yetkiniz yok.', { error: true }); return; }
    toast('Kanal silindi.'); onSaved();
  };
  return (
    <Modal title="Kanallar" subtitle="Ağırlık, kanalın iş yüküdür (1–10). Sistem toplam ağırlığı kişilere eşit dağıtır." onClose={onClose}>
      {edit ? (
        <form onSubmit={save}>
          <Field label="Kanal adı" required><input value={edit.name} maxLength={60} onChange={e => set('name', e.target.value)} placeholder="Örn. HK grubu" /></Field>
          <Field label="Tür"><select value={edit.kind} onChange={e => set('kind', e.target.value)}>{Object.entries(KINDS).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></Field>
          <Field label="Ağırlık"><select value={edit.weight} onChange={e => set('weight', e.target.value)}>{Array.from({ length: 10 }, (_, i) => <option key={i + 1} value={i + 1}>{i + 1}</option>)}</select></Field>
          {edit.id && <label className="pill"><input type="checkbox" checked={edit.active} onChange={e => set('active', e.target.checked)} />Aktif (dağıtıma girer)</label>}
          {msg && <Msg>{msg}</Msg>}
          <div className="actions">
            <button type="submit" className="btn" disabled={busy}>Kaydet</button>
            <button type="button" className="btn ghost" onClick={() => { setEdit(null); setMsg(''); }}>Vazgeç</button>
          </div>
        </form>
      ) : (<>
        <ul className="duty-list">
          {channels.map(ch => (
            <li key={ch.id}>
              <span className="duty-name"><b>{ch.name}</b><span className="meta">{KINDS[ch.kind]} · ağırlık {ch.weight}</span></span>
              {!ch.active && <span className="badge">Pasif</span>}
              <button type="button" className="btn ghost sm" onClick={() => setEdit({ ...ch })}>Düzenle</button>
              <button type="button" className="btn quiet sm" onClick={() => remove(ch)}>Sil</button>
            </li>
          ))}
        </ul>
        <div className="actions"><button type="button" className="btn" onClick={() => setEdit({ name: '', kind: 'whatsapp', weight: 1, active: true })}>Kanal ekle</button></div>
      </>)}
    </Modal>
  );
}
