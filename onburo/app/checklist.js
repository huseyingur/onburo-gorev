'use client';
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { compressJpeg } from '../lib/image';
import { Icon, Field, Msg, toast, errText } from './ui';
import { canTake } from '../lib/util';

/* Görev sorgularına alt maddeleri ve kasa devri kaydını ekler */
export const TASK_SELECT = '*, task_items(id,label,assignee,done,sort,auto_assigned), cash_handovers(giver,receiver,report_path)';
const one = x => (Array.isArray(x) ? x[0] : x) || null; // PostgREST bire-bir ilişkiyi nesne ya da dizi döndürebilir
export const itemsOf = t => [...(t.task_items || [])].sort((a, b) => a.sort - b.sort);
export const cashOf = t => one(t.cash_handovers);

/* ---------- Görev kartı içindeki alt maddeler ---------- */
export function ItemsList({ t, c, fold }) {
  const items = itemsOf(t);
  // Vardiya görünümünde kapalı başlar; kişinin bekleyen maddesi varsa açık
  const [own, setOpen] = useState(() => items.some(i => !i.done && i.assignee === c.me.id));
  const open = !fold || fold.force || own;
  if (!items.length) return null;
  const fail = error => toast('Kaydedilemedi: ' + (error ? errText(error) : 'bu maddeyi değiştirme yetkiniz yok.'), { error: true });
  // Yönetim görevlerinin maddeleri resepsiyoniste atanamaz (görevi göremez)
  const mgrOnly = !!c.catList.find(k => k.id === t.category_id)?.mgr_only;
  const tick = async i => {
    const done = !i.done;
    const { data, error } = await supabase.from('task_items').update({ done }).eq('id', i.id).select('id');
    if (error || !data?.length) { fail(error); return; }
    const next = t.task_items.map(x => (x.id === i.id ? { ...x, done } : x));
    // Veritabanı tetikleyicisiyle aynı kural: tüm maddeler bitince görev tamamlanır, madde geri alınınca yeniden açılır
    const f = { task_items: next };
    if (t.kind === 'normal' && t.status === 'open' && next.every(x => x.done)) { f.status = 'done'; f.completed_at = new Date().toISOString(); f.completed_by = c.me.id; toast('Tüm maddeler tamamlandı, görev kapatıldı.'); }
    if (t.kind === 'normal' && t.status === 'done' && !done) { f.status = 'open'; f.completed_at = null; f.completed_by = null; }
    c.patch(t.id, f);
  };
  const reassign = async (i, uid) => {
    const { data, error } = await supabase.from('task_items').update({ assignee: uid || null }).eq('id', i.id).select('id');
    if (error || !data?.length) { fail(error); return; }
    // Elle atama "plana göre" işaretini veritabanı tetikleyicisi siler; ekranda da aynısı yapılır
    c.patch(t.id, { task_items: t.task_items.map(x => (x.id === i.id ? { ...x, assignee: uid || null, auto_assigned: false } : x)) });
  };
  return (
    <div className="items">
      {fold && (
        <button type="button" className="foldbtn" aria-expanded={open} onClick={() => setOpen(!open)}>
          <Icon name={open ? 'down' : 'right'} size={16} />Maddeler <span className="count-quiet">{items.filter(i => i.done).length}/{items.length}</span>
        </button>
      )}
      {open && items.map(i => (
        <div key={i.id} className={`item ${i.done ? 'done' : ''} ${i.assignee === c.me.id ? 'mine' : ''}`}>
          <label>
            <input type="checkbox" checked={i.done} disabled={t.status === 'cancelled' || !canTake(c.me, t.allowed_groups)} title={!canTake(c.me, t.allowed_groups) ? 'Grubunuz bu görevi yapamaz' : undefined} onChange={() => tick(i)} />
            <span>{i.label}</span>
          </label>
          {i.auto_assigned && i.assignee && <span className="badge" title="Shift planına göre otomatik atandı. Elle değiştirirseniz işaret kalkar ve plan bu maddeye bir daha dokunmaz.">Plana göre</span>}
          {c.isMgr
            ? <select className="assign" value={i.assignee || ''} onChange={e => reassign(i, e.target.value)} aria-label={`Sorumlu: ${i.label}`}>
                <option value="">Atanmamış</option>
                {c.people.filter(p => p.id === i.assignee || (p.active && canTake(p, t.allowed_groups) && !(mgrOnly && p.role === 'receptionist'))).map(p => <option key={p.id} value={p.id}>{p.full_name || p.username}</option>)}
              </select>
            : <span className="meta">{c.names[i.assignee] || 'Atanmamış'}</span>}
        </div>
      ))}
    </div>
  );
}

/* ---------- Şablon formunda alt madde düzenleyici ---------- */
// Her madde: { label, by: { A: kişiId, B: kişiId, ... } } — sorumlu seçili her vardiya için ayrı seçilir
export function ItemsEditor({ items, setItems, people, mgrOnly, shifts, allowed = [] }) {
  const upd = (k, f) => setItems(items.map((x, n) => (n === k ? { ...x, ...f } : x)));
  const setBy = (k, s, v) => upd(k, { by: { ...(items[k].by || {}), [s]: v } });
  const staff = people.filter(p => p.active && canTake(p, allowed) && !(mgrOnly && p.role === 'receptionist'));
  return (
    <div className="field">
      <span className="label">Alt maddeler <span className="opt">(isteğe bağlı)</span></span>
      <div className="hint">{shifts.length > 1 ? 'Sorumlu her vardiya için ayrı seçilir.' : 'Her madde ayrı bir kişiye atanabilir.'}</div>
      {items.map((it, k) => (
        <div key={k} className="subitem">
          <div className="inline">
            <input className="grow" placeholder="örn. Casino grubu" value={it.label} onChange={e => upd(k, { label: e.target.value })} aria-label={`${k + 1}. madde`} />
            <button type="button" className="btn quiet icon" aria-label={`${k + 1}. maddeyi sil`} onClick={() => setItems(items.filter((_, n) => n !== k))}><Icon name="close" /></button>
          </div>
          <div className="inline wrap">
            {shifts.map(s => (
              <label key={s} className="inline meta">
                {shifts.length > 1 ? s : 'Sorumlu'}
                <select value={it.by?.[s] || ''} onChange={e => setBy(k, s, e.target.value)} aria-label={`${k + 1}. madde, ${s} vardiyası sorumlusu`}>
                  <option value="">Atanmamış</option>
                  {staff.map(p => <option key={p.id} value={p.id}>{p.full_name || p.username}</option>)}
                </select>
              </label>
            ))}
          </div>
        </div>
      ))}
      <button type="button" className="btn ghost sm start" onClick={() => setItems([...items, { label: '', by: {} }])}>+ Madde ekle</button>
    </div>
  );
}

/* ---------- Kasa devri ---------- */
export function CashInfo({ t, c }) {
  const h = cashOf(t);
  if (!h) return null;
  const view = async e => {
    e.preventDefault();
    const w = window.open('', '_blank'); // tıklama anında aç (açılır pencere engelleyicileri için)
    const { data } = await supabase.storage.from('kasa-raporlari').createSignedUrl(h.report_path, 300);
    if (data?.signedUrl && w) w.location.href = data.signedUrl;
    else { if (w) w.close(); toast('Kasa raporu açılamadı. Tekrar deneyin.', { error: true }); }
  };
  return (
    <div className="desc">
      Devreden: <b>{c.names[h.giver] || '—'}</b> → Alan: <b>{c.names[h.receiver] || '—'}</b> · <button type="button" className="linkbtn inl" onClick={view}>Kasa raporu</button>
    </div>
  );
}

export function CashForm({ t, c, onCancel, onDone }) {
  const existing = cashOf(t);
  const people = c.people.filter(p => p.active);
  const [giver, setGiver] = useState(existing?.giver || c.me.id);
  const [receiver, setReceiver] = useState(existing?.receiver || '');
  const [file, setFile] = useState(null); const [preview, setPreview] = useState('');
  const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  useEffect(() => () => { if (preview) URL.revokeObjectURL(preview); }, [preview]);

  const pick = async e => {
    const f = e.target.files?.[0]; if (!f) return;
    try { const blob = await compressJpeg(f); setFile(blob); setPreview(URL.createObjectURL(blob)); setMsg(''); }
    catch { setFile(null); setPreview(''); setMsg('Fotoğraf okunamadı. Başka bir fotoğraf deneyin.'); }
  };
  const save = async e => {
    e.preventDefault(); setMsg('');
    if (!giver || !receiver) { setMsg('Devreden ve alan kişiyi seçin.'); return; }
    if (giver === receiver) { setMsg('Devreden ve alan kişi aynı olamaz.'); return; }
    if (!file && !existing) { setMsg('Kasa raporu fotoğrafını ekleyin.'); return; }
    setBusy(true);
    let path = existing?.report_path;
    if (file) {
      path = `${t.id}/${Date.now()}.jpg`;
      const up = await supabase.storage.from('kasa-raporlari').upload(path, file, { contentType: 'image/jpeg' });
      if (up.error) { setBusy(false); setMsg('Fotoğraf yüklenemedi: ' + errText(up.error)); return; }
    }
    const row = { task_id: t.id, giver, receiver, report_path: path };
    const r = existing ? await supabase.from('cash_handovers').update(row).eq('task_id', t.id).select('task_id') : await supabase.from('cash_handovers').insert(row);
    if (!r.error && existing && !r.data?.length) { setBusy(false); setMsg('Tamamlanmış kasa devrini yalnızca yönetici veya süpervizör değiştirebilir.'); return; }
    if (r.error) {
      setBusy(false);
      setMsg(r.error.code === '42501' ? 'Devreden veya alan kişi siz olmalısınız (ya da yönetici).' : 'Kaydedilemedi: ' + errText(r.error));
      return;
    }
    const u = await supabase.from('tasks').update({ status: 'done', completed_at: new Date().toISOString() }).eq('id', t.id);
    setBusy(false);
    if (u.error) { setMsg('Kayıt alındı ama görev tamamlanamadı: ' + errText(u.error)); return; }
    onDone();
  };
  const options = people.map(p => <option key={p.id} value={p.id}>{p.full_name || p.username}</option>);
  return (
    <form onSubmit={save}>
      <div className="grid">
        <Field label="Kasayı devreden" required><select value={giver} onChange={e => setGiver(e.target.value)}><option value="">Seçin…</option>{options}</select></Field>
        <Field label="Kasayı alan" required><select value={receiver} onChange={e => setReceiver(e.target.value)} data-autofocus><option value="">Seçin…</option>{options}</select></Field>
      </div>
      <Field label={existing ? 'Kasa raporu fotoğrafı' : 'Kasa raporu fotoğrafı (zorunlu)'} hint={existing ? 'Boş bırakırsanız mevcut rapor kalır.' : 'Telefonda kameradan çekebilir veya galeriden seçebilirsiniz.'}>
        <input type="file" accept="image/*" onChange={pick} />
      </Field>
      {preview && <img className="preview-img" src={preview} alt="Kasa raporu önizleme" />}
      <Msg>{msg}</Msg>
      <div className="actions">
        <button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Devri tamamla'}</button>
        <button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button>
      </div>
    </form>
  );
}
