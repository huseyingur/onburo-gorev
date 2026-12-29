'use client';
/* Vardiyayı Kapat (checklist → vardiya kontrolleri → kasa devri → devir sebepleri → açık notlar → iki imza) ve Vardiya Devirleri takip sayfası */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { opDayStr, addDays, zonedIso, SHIFT_START, fmtD, fmtDT } from '../lib/util';
import { compressJpeg } from '../lib/image';
import { useLoad, Loaded } from './data';
import { SHIFT_NAME, nameOf } from './common';
import { Field, Msg, Empty, toast, ask, errText } from './ui';
import { PendingChecksCard } from './checkin-onay';
import { TUR_ADI } from './kontrol-ortak';
import { sira } from '../lib/onay';
import { ozetReport } from '../lib/ozet/report';
import { savePdf } from './pdfsave';

const SHIFT_KEYS = ['A', 'B', 'C'];
const startMs = (d, s) => new Date(zonedIso(s === 'C' ? addDays(d, 1) : d, SHIFT_START[s])).getTime();
const label = (d, s) => `${fmtD(d)} · ${SHIFT_NAME(s)}`;
const STATUS = { bekliyor: ['Devralan imzası bekliyor', 'is-late'], kapali: ['Kapatıldı', 'is-ok'], iade: ['İade edildi', 'is-urgent'] };

// Devir sistemi 17.12.2026 A vardiyasıyla başladı: öncesi kapatılmak üzere listelenmez, eksik sayılmaz
const FIRST_DAY = '2026-12-17';

/* from gününden bugüne başlamış vardiyalar, en yenisi önce */
function startedShifts(from) {
  const out = []; const now = Date.now();
  if (from < FIRST_DAY) from = FIRST_DAY;
  for (let d = opDayStr(); d >= from; d = addDays(d, -1))
    for (const s of [...SHIFT_KEYS].reverse()) if (startMs(d, s) <= now) out.push({ date: d, shift: s, key: `${d}|${s}` });
  return out;
}

async function sign(body) {
  const { data } = await supabase.auth.getSession();
  const r = await fetch('/api/devir', { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${data.session?.access_token || ''}` }, body: JSON.stringify(body) });
  const j = await r.json().catch(() => ({}));
  return r.ok ? '' : j.error || 'İşlem yapılamadı. Tekrar deneyin.';
}

export function CashPhoto({ path }) {
  const view = async () => {
    const w = window.open('', '_blank');
    if (!w) { toast('Pop-up engellendi. Tarayıcınızda bu site için pop-up iznini açıp tekrar deneyin.', { error: true }); return; }
    const { data, error } = await supabase.storage.from('kasa-raporlari').createSignedUrl(path, 300);
    if (data?.signedUrl) { w.location.href = data.signedUrl; return; }
    w.close();
    if (error) console.error('Kasa formu signed URL hatası:', error);
    toast(`Kasa formu açılamadı${error ? ': ' + errText(error) : ''}. Tekrar deneyin.`, { error: true });
  };
  return <button type="button" className="linkbtn inl" onClick={view}>Kasa formunu aç</button>;
}

/* İmzalanan andaki liste */
function Snapshot({ s }) {
  const list = s.checklist || []; const tasks = s.tasks || []; const notes = s.notes || [];
  return (<>
    <h3>Checklist ({list.length})</h3>
    {!list.length && <p className="meta">Bu vardiyada checklist görevi yok.</p>}
    {list.map(t => (
      <div key={t.id} className="hn">
        {t.status === 'done' ? '✔' : '✖'} {t.title}
        <div className="meta">{t.status === 'cancelled' ? `İptal: ${t.cancel_reason || ''}` : [t.done_by, t.done_at && fmtDT(t.done_at)].filter(Boolean).join(' · ')}</div>
        {t.items?.map((i, n) => <div key={n} className="meta">{i.done ? '✔' : '✖'} {i.label}</div>)}
      </div>
    ))}
    <h3>Devredilen görevler ({tasks.length})</h3>
    {!tasks.length && <p className="meta">Devredilen görev yok.</p>}
    {tasks.map(t => (
      <div key={t.id} className="hn">{t.title}
        <div className="meta">{[label(t.due_date, t.shift), t.who].filter(Boolean).join(' · ')}</div>
        <div><b>Sebep:</b> {t.reason}</div>
      </div>
    ))}
    {s.atlamalar?.length > 0 && <><h3>Atlanan kontroller ({s.atlamalar.length})</h3>
      {s.atlamalar.map(a => <div key={a.tur} className="hn">{TUR_ADI[a.tur] || a.tur}<div className="meta">{a.who || '—'} · {fmtDT(a.at)}</div><div><b>Sebep:</b> {a.sebep}</div></div>)}</>}
    <h3>Açık vardiya notları ({notes.length})</h3>
    {!notes.length && <p className="meta">Açık not yok.</p>}
    {notes.map(n => <div key={n.id} className="hn"><div className="meta">{SHIFT_NAME(n.from_shift)} · {n.author || '—'} · {fmtDT(n.created_at)}</div><div className="pre">{n.body}</div></div>)}
  </>);
}

function PinInput({ value, onChange, label: l }) {
  return <Field label={l} required><input type="password" inputMode="numeric" autoComplete="off" maxLength={6} value={value} onChange={e => onChange(e.target.value.replace(/\D/g, ''))} /></Field>;
}

/* ---------- Devralan ---------- */
function Receive({ r, c }) {
  const others = c.people.filter(p => p.active && p.username && p.id !== r.giver);
  const [who, setWho] = useState(others.some(p => p.id === c.me.id) ? c.me.id : '');
  const [pin, setPin] = useState(''); const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);

  const run = async (body, done) => {
    setMsg('');
    const u = others.find(p => p.id === who);
    if (!u) { setMsg('Devralan kişiyi seçin.'); return; }
    if (!pin) { setMsg('PIN girin.'); return; }
    setBusy(true);
    const err = await sign({ ...body, id: r.id, username: u.username, pin });
    setBusy(false); setPin('');
    if (err) { setMsg(err); return; }
    toast(done); c.bump();
  };
  const reject = async () => {
    const reason = await ask({ title: 'Devir iade edilsin mi?', body: 'Devreden düzeltip yeniden imzalar.', input: '', label: 'İade sebebi', confirm: 'İade et', danger: true });
    if (reason) run({ action: 'iade', reason }, 'Devir iade edildi.');
  };

  return (
    <div className="card">
      <h2>{label(r.duty_date, r.shift)} <span className="badge is-late">Devralan bekleniyor</span></h2>
      <p className="meta">Devreden: <b>{c.names[r.giver] || '—'}</b> · imzaladı: {fmtDT(r.giver_at)} · <CashPhoto path={r.cash_path} /></p>
      <Snapshot s={r.snapshot} />
      {!c.preview && <>
        <h3>Devralan imzası</h3>
        <p className="meta">Kasayı sayıp formla karşılaştırın, listeyi okuyun. Tutmuyorsa iade edin.</p>
        <div className="grid">
          <Field label="Devralan" required><select value={who} onChange={e => setWho(e.target.value)}><option value="">Seçin…</option>{others.map(p => <option key={p.id} value={p.id}>{nameOf(p)}</option>)}</select></Field>
          <PinInput label="Devralanın PIN kodu" value={pin} onChange={setPin} />
        </div>
        <Msg>{msg}</Msg>
        <div className="actions">
          <button type="button" className="btn" disabled={busy} onClick={() => run({ action: 'al' }, 'Vardiya kapatıldı.')}>{busy ? 'İmzalanıyor…' : 'Kontrol ettim, imzala ve vardiyayı kapat'}</button>
          <button type="button" className="btn ghost" disabled={busy} onClick={reject}>İade et</button>
        </div>
      </>}
    </div>
  );
}

/* ---------- Devreden: 5 adım ---------- */
function Hand({ c, date, shift, prevReasons }) {
  const s = useLoad(async () => {
    const { data, error } = await supabase.rpc('devir_onizleme', { p_date: date, p_shift: shift });
    if (error) throw error;
    return data;
  }, c.ver, [date, shift], null);
  const [reasons, setReasons] = useState({});
  const [file, setFile] = useState(null); const [preview, setPreview] = useState('');
  const [pin, setPin] = useState(''); const [msg, setMsg] = useState(''); const [busy, setBusy] = useState(false);
  const [note, setNote] = useState(''); const [noteBusy, setNoteBusy] = useState(false);
  // Kapatırken son not eklenebilir; devir Resepsiyon içindir
  const addNote = async () => {
    setNoteBusy(true);
    const { error } = await supabase.from('handover_notes').insert({ department: 'resepsiyon', from_shift: shift, body: note.trim() });
    setNoteBusy(false);
    if (error) { toast('Not kaydedilemedi: ' + errText(error), { error: true }); return; }
    setNote(''); toast('Vardiya notu eklendi.'); c.bump();
  };

  // Süpervizör ve üstü: yapılamayan kontrolü sebep yazarak geçer (rapora yazılır)
  const skip = async tur => {
    const sebep = await ask({ title: `${TUR_ADI[tur]} atlansın mı?`, body: 'Sebep vardiya devrinde ve Vardiya Özeti\'nde görünür.', input: '', label: 'Atlama sebebi', confirm: 'Atla', danger: true });
    if (!sebep) return;
    const { error } = await supabase.rpc('kontrol_atla', { p_date: date, p_shift: shift, p_tur: tur, p_not: sebep });
    if (error) { toast(errText(error), { error: true }); return; }
    toast('Kontrol atlandı.'); c.bump();
  };

  useEffect(() => () => { if (preview) URL.revokeObjectURL(preview); }, [preview]); // eski önizlemeler bellekte kalmaz

  const pick = async e => {
    const f = e.target.files?.[0]; if (!f) return;
    try { const blob = await compressJpeg(f); setFile(blob); setPreview(URL.createObjectURL(blob)); setMsg(''); }
    catch { setFile(null); setPreview(''); setMsg('Fotoğraf okunamadı. Başka bir fotoğraf deneyin.'); }
  };

  return (
    <Loaded s={s}>
      {s.data && (() => {
        const openList = s.data.checklist.filter(t => t.status === 'open');
        const tasks = s.data.tasks; const notes = s.data.notes;
        const checks = s.data.kontroller || [];
        const reasonOf = t => reasons[t.id] ?? prevReasons[t.id] ?? '';
        const missing = tasks.filter(t => reasonOf(t).trim().length < 3).length;
        const ready = !openList.length && !checks.length && file && !missing && pin && !note.trim();
        const submit = async e => {
          e.preventDefault(); setMsg(''); setBusy(true);
          const path = `devir/${date}-${shift}-${Date.now()}.jpg`;
          const up = await supabase.storage.from('kasa-raporlari').upload(path, file, { contentType: 'image/jpeg' });
          if (up.error) { setBusy(false); setMsg('Fotoğraf yüklenemedi: ' + errText(up.error)); return; }
          const err = await sign({ action: 'devret', date, shift, cash_path: path, reasons: Object.fromEntries(tasks.map(t => [t.id, reasonOf(t)])), pin });
          setBusy(false); setPin('');
          if (err) { setMsg(err); return; }
          toast('İmzalandı. Devralan vardiyanın imzası bekleniyor.'); c.bump();
        };
        return (
          <form onSubmit={submit}>
            <div className="card">
              <h2>1. Checklist <span className={`badge ${openList.length ? 'is-urgent' : 'is-ok'}`}>{openList.length ? `${openList.length} açık` : 'Tamam'}</span></h2>
              {openList.map(t => (
                <div key={t.id} className="hn">{t.title}
                  {t.items.filter(i => !i.done).map((i, n) => <div key={n} className="meta">✖ {i.label}</div>)}
                </div>
              ))}
              {openList.length > 0 && <p className="meta">Açık checklist maddesi varken vardiya kapatılamaz. <a href="#shift">Vardiya Görevleri'ne git</a></p>}
            </div>
            <div className="card">
              <h2>2. Vardiya kontrolleri <span className={`badge ${checks.length ? 'is-urgent' : 'is-ok'}`}>{checks.length ? `${checks.length} eksik` : 'Tamam'}</span></h2>
              {checks.map(k => (
                <div key={k.tur} className="hn">{TUR_ADI[k.tur]}
                  <div className="meta">{k.neden === 'acik' ? 'Başlatıldı, onaya gönderilmedi' : 'Bu vardiyada yapılmadı'}</div>
                  <div className="inline">
                    <a className="btn sm" href={`#checkin/${k.tur}/${k.id || ''}/${date}/${shift}`}>{k.neden === 'acik' ? 'Devam et' : 'Kontrole git'}</a>
                    {!c.preview && sira(c.me) >= 2 && <button type="button" className="btn ghost sm" onClick={() => skip(k.tur)}>Sebep yazıp atla</button>}
                  </div>
                </div>
              ))}
              {checks.length > 0 && <p className="meta">Kontroller tamamlanmadan vardiya devredilemez.</p>}
            </div>
            <div className="card">
              <h2>3. Kasa devri <span className={`badge ${file ? 'is-ok' : 'is-late'}`}>{file ? 'Form eklendi' : 'Form bekleniyor'}</span></h2>
              <Field label="Kasa formu fotoğrafı" required hint="Formu hazırlayıp imzalayın, fotoğrafını ekleyin. Devralan kasayı sayıp ayrıca imzalar.">
                <input type="file" accept="image/*" onChange={pick} />
              </Field>
              {/* eslint-disable-next-line @next/next/no-img-element -- cihazdaki geçici önizleme (blob) */}
              {preview && <img className="preview-img" src={preview} alt="Kasa formu önizleme" />}
            </div>
            <div className="card">
              <h2>4. Devredilecek görevler <span className={`badge ${missing ? 'is-late' : 'is-ok'}`}>{missing ? `${missing} sebep eksik` : 'Tamam'}</span></h2>
              {!tasks.length && <p className="meta">Devredilecek açık görev yok.</p>}
              {tasks.map(t => (
                <Field key={t.id} label={t.title} hint={[label(t.due_date, t.shift), t.who].filter(Boolean).join(' · ')}>
                  <input value={reasonOf(t)} maxLength={300} placeholder="Neden devrediliyor?" onChange={e => setReasons(x => ({ ...x, [t.id]: e.target.value }))} />
                </Field>
              ))}
              {tasks.length > 0 && <p className="meta">Biten işi sebep yazmak yerine <a href="#shift">tamamlayın</a>.</p>}
            </div>
            <div className="card">
              <h2>5. Açık vardiya notları <span className="badge">{notes.length}</span></h2>
              {notes.map(n => <div key={n.id} className="hn"><div className="meta">{SHIFT_NAME(n.from_shift)} · {n.author || '—'} · {fmtDT(n.created_at)}</div><div className="pre">{n.body}</div></div>)}
              <p className="meta">Açık notlar yeni vardiyaya aktarılır. <a href="#handover">Notları kapat</a></p>
              {!c.preview && c.can('devir', 'add') && <>
                <Field label="Vardiya notu" optional hint="Sonraki vardiyanın bilmesi gerekenler. Takip edilecek işleri Bugün ekranındaki Trace / Takip bölümüne girin.">
                  <textarea value={note} maxLength={2000} onChange={e => setNote(e.target.value)} />
                </Field>
                <button type="button" className="btn ghost" disabled={noteBusy || !note.trim()} onClick={addNote}>{noteBusy ? 'Ekleniyor…' : 'Notu ekle'}</button>
              </>}
            </div>
            {!c.preview && <div className="card">
              <h2>İmza: {nameOf(c.me)}</h2>
              <PinInput label="PIN kodunuz" value={pin} onChange={setPin} />
              <Msg>{msg}</Msg>
              {note.trim() && <p className="meta">Yazdığınız vardiya notunu imzalamadan önce ekleyin.</p>}
              <div className="actions"><button className="btn" disabled={!ready || busy}>{busy ? 'İmzalanıyor…' : 'İmzala ve devret'}</button></div>
            </div>}
          </form>
        );
      })()}
    </Loaded>
  );
}

export function CloseScreen({ c }) {
  const [picked, setPicked] = useState('');
  const [openedAt] = useState(() => Date.now()); // form doldurulurken varsayılan vardiya kendiliğinden değişmesin
  const s = useLoad(async () => {
    const [open, last] = await Promise.all([
      supabase.from('shift_closings').select('*').gte('duty_date', addDays(opDayStr(), -3)).neq('status', 'iade').order('giver_at', { ascending: false }),
      supabase.from('shift_closings').select('*').order('giver_at', { ascending: false }).limit(1),
    ]);
    if (open.error || last.error) throw open.error || last.error;
    return { list: open.data, last: last.data[0] || null };
  }, c.ver, [], { list: [], last: null });

  const done = new Set(s.data.list.map(r => `${r.duty_date}|${r.shift}`));
  const options = startedShifts(addDays(opDayStr(), -2)).filter(o => !done.has(o.key)).slice(0, 4);
  // Varsayılan: en az 2 saat önce başlamış son vardiya (16:05'te kapatılan vardiya A'dır)
  const sel = options.find(o => o.key === picked) || options.find(o => startMs(o.date, o.shift) <= openedAt - 2 * 3600e3) || options[0];
  const pending = s.data.list.filter(r => r.status === 'bekliyor');
  const rejected = s.data.last?.status === 'iade' ? s.data.last : null;
  const prevReasons = Object.fromEntries((s.data.last?.snapshot?.tasks || []).map(t => [t.id, t.reason]));

  return (
    <Loaded s={s}>
      <PendingChecksCard c={c} />
      {rejected && <div className="notice is-warn" role="alert">{label(rejected.duty_date, rejected.shift)} devri iade edildi ({c.names[rejected.rejected_by] || '—'}): {rejected.reject_reason}</div>}
      {pending.map(r => <Receive key={r.id} r={r} c={c} />)}
      {sel ? (<>
        <div className="toolbar">
          <label className="inline meta">Kapatılacak vardiya
            <select value={sel.key} onChange={e => setPicked(e.target.value)}>{options.map(o => <option key={o.key} value={o.key}>{label(o.date, o.shift)}</option>)}</select>
          </label>
        </div>
        <Hand key={sel.key} c={c} date={sel.date} shift={sel.shift} prevReasons={prevReasons} />
      </>) : <Empty title="Kapatılacak vardiya yok" />}
    </Loaded>
  );
}

/* Bugün sayfası: son devirden gelen, hâlâ açık görevler */
export function CarriedBanner({ c }) {
  const s = useLoad(async () => {
    if (!c.can('vardiya_kapat', 'view')) return null;
    const { data, error } = await supabase.from('shift_closings').select('*').neq('status', 'iade').order('giver_at', { ascending: false }).limit(1);
    if (error) throw error;
    const r = data[0]; const ids = (r?.snapshot?.tasks || []).map(t => t.id);
    if (!ids.length) return r ? { r, tasks: [] } : null;
    const open = await supabase.from('tasks').select('id').in('id', ids).eq('status', 'open');
    if (open.error) throw open.error;
    const have = new Set(open.data.map(t => t.id));
    return { r, tasks: r.snapshot.tasks.filter(t => have.has(t.id)) };
  }, c.ver, [], null);
  const d = s.data;
  if (s.error && !d) return <div className="notice is-warn" role="alert">Devredilen işler yüklenemedi. <button type="button" className="linkbtn inl" onClick={s.retry}>Tekrar dene</button></div>;
  if (!d) return null;
  if (d.r.status !== 'bekliyor' && !d.tasks.length) return null;
  return (
    <details className="aside-card" open={d.r.status === 'bekliyor'}>
      <summary><b>Devir: {label(d.r.duty_date, d.r.shift)}</b><span className="preview">{d.r.status === 'bekliyor' ? 'Devralan imzası bekliyor' : `${d.tasks.length} devredilen iş açık`}</span></summary>
      {d.tasks.map(t => <div key={t.id} className="hn">{t.title}<div className="meta">{t.reason}</div></div>)}
      <a className="more" href="#kapat">{d.r.status === 'bekliyor' ? 'Devral' : 'Vardiyayı Kapat'}</a>
    </details>
  );
}

/* ---------- Takip sayfası ---------- */
const print = e => {
  const el = e.currentTarget.closest('details');
  el.classList.add('print-target'); document.body.classList.add('printing');
  window.addEventListener('afterprint', () => { el.classList.remove('print-target'); document.body.classList.remove('printing'); }, { once: true });
  window.print();
};

/* Devir kaydının "Özet" formatındaki raporu: yalnızca açılınca (lazy) yüklenir; yetkisiz kullanıcıda sessizce gizlenir */
function OzetInline({ id }) {
  const [state, setState] = useState({ loading: true });
  useEffect(() => {
    let live = true;
    supabase.rpc('vardiya_ozeti', { p_id: id }).then(({ data, error }) => {
      if (!live) return;
      if (error || !data) { setState({ hidden: true }); return; }
      setState({ model: ozetReport(data) });
    });
    return () => { live = false; };
  }, [id]);
  if (!state || state.loading) return <p className="meta">Özet yükleniyor…</p>;
  if (state.hidden || !state.model) return null;
  const { model } = state;
  return (
    <div className="ozet-inline">
      <h3>Vardiya Özeti</h3>
      <div className="toolbar"><button type="button" className="btn ghost sm" onClick={() => savePdf(model)}>Özeti PDF indir</button></div>
      <p><b>{model.status}</b></p>
      {model.meta.map(([k, v]) => <p key={k} className="meta">{k}: {v}</p>)}
      <p className="meta">{model.summary.map(([k, v]) => `${k}: ${v}`).join(' · ')}</p>
      {model.sections.map(sec => (
        <div key={sec.title} style={{ marginTop: 12 }}>
          <h4 style={{ marginBottom: 4 }}>{sec.title}</h4>
          {!sec.rows.length ? <p className="meta">{sec.empty}</p> : (
            <table className="rtable"><thead><tr>{sec.head.map(h => <th key={h}>{h}</th>)}</tr></thead><tbody>
              {sec.rows.map((row, i) => <tr key={i}>{row.map((v, n) => <td key={n} data-label={sec.head[n]} className="pre">{v}</td>)}</tr>)}
            </tbody></table>)}
        </div>
      ))}
    </div>
  );
}

export function DevirlerScreen({ c }) {
  const [days, setDays] = useState(14);
  const [openIds, setOpenIds] = useState(() => new Set());
  const s = useLoad(async () => {
    const from = addDays(opDayStr(), -days);
    const [list, first] = await Promise.all([
      supabase.from('shift_closings').select('*').gte('duty_date', from).order('duty_date', { ascending: false }).order('giver_at', { ascending: false }),
      supabase.from('shift_closings').select('duty_date,shift').order('duty_date').order('shift').limit(1),
    ]);
    if (list.error || first.error) throw list.error || first.error;
    return { list: list.data, first: first.data[0] || null, from, now: Date.now() };
  }, c.ver, [days], { list: [], first: null, from: '', now: 0 });

  const { list, first, from, now } = s.data;
  // Kapatılmamış: ilk kayıttan sonraki, bitmiş ve iade dışında kaydı olmayan vardiyalar
  const done = new Set(list.filter(r => r.status !== 'iade').map(r => `${r.duty_date}|${r.shift}`));
  const missing = first ? startedShifts(from > first.duty_date ? from : first.duty_date)
    .filter(o => now >= startMs(o.date, o.shift) + 8 * 3600e3 && !done.has(o.key) && o.key.replace('|', '') > first.duty_date + first.shift) : [];

  return (<>
    <div className="toolbar">
      <label className="inline meta">Dönem
        <select value={days} onChange={e => setDays(Number(e.target.value))}>{[7, 14, 30, 90].map(n => <option key={n} value={n}>Son {n} gün</option>)}</select>
      </label>
    </div>
    <Loaded s={s}>
      {missing.length > 0 && <div className="notice is-warn" role="alert"><b>{missing.length} vardiya kapatılmadı:</b> <span>{missing.slice(0, 9).map(o => label(o.date, o.shift)).join(', ')}{missing.length > 9 ? '…' : ''}</span></div>}
      {!list.length && <Empty title="Bu dönemde devir kaydı yok">Kayıtlar "Vardiyayı Kapat" ile oluşur.</Empty>}
      {list.map(r => (
        <details className="card" key={r.id} onToggle={e => { if (e.target.open) setOpenIds(set => new Set(set).add(r.id)); }}>
          <summary>
            <b>{label(r.duty_date, r.shift)}</b> <span className={`badge ${STATUS[r.status][1]}`}>{STATUS[r.status][0]}</span>
            <div className="meta">{c.names[r.giver] || '—'} → {c.names[r.receiver] || '—'} · {(r.snapshot.tasks || []).length} devredilen görev · {(r.snapshot.notes || []).length} açık not</div>
          </summary>
          <p className="meta">Devreden: <b>{c.names[r.giver] || '—'}</b> (PIN imzası {fmtDT(r.giver_at)})<br />
            Devralan: <b>{c.names[r.receiver] || '—'}</b>{r.receiver_at && ` (PIN imzası ${fmtDT(r.receiver_at)})`}<br />
            <CashPhoto path={r.cash_path} /></p>
          {r.status === 'iade' && <div className="notice is-warn">İade eden: {c.names[r.rejected_by] || '—'} · {fmtDT(r.rejected_at)} · {r.reject_reason}</div>}
          <Snapshot s={r.snapshot} />
          {openIds.has(r.id) && <OzetInline id={r.id} />}
          <div className="actions"><button type="button" className="btn ghost" onClick={print}>Yazdır / PDF</button></div>
        </details>
      ))}
    </Loaded>
  </>);
}
