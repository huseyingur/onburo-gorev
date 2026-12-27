'use client';
/* Kayıt Belgesi Kontrol: resepsiyonistin kayıt belgesindeki oda no + isim, PMS giriş listesiyle doğrulanır.
   Yeşil: onaylanır. Sarı: bilinçli onay. Kırmızı: onaylanamaz. Listede yok: istisna kaydı (açık kalır, ikinci kişi kapatır). */
import { useCallback, useEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { readWorkbook } from '../lib/shiftplan';
import { fmtDT } from '../lib/util';
import { parsePms } from '../lib/checkin/pms';
import { verifyEntry, reconcile } from '../lib/kayit/verify';
import { noPhone, isCasino } from '../lib/kayit/phone';
import { kayitReport } from '../lib/kayit/report';
import { DURUM } from '../lib/onay';
import { savePdf } from './pdfsave';
import { OnayBar } from './onaybar';
import { ask, toast, errText, Field, Msg, Segmented, Loading, Empty, DateInput } from './ui';

const XLSX = '.xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const COLOR = { uyumlu: 'var(--ok)', benzer: 'var(--sap)', farkli: 'var(--late)', listede_yok: 'var(--late)' };
const LABEL = { uyumlu: '✅ Uyumlu', benzer: '⚠️ Benzer / kısmi', farkli: '❌ Farklı kişi', listede_yok: '❌ Listede yok' };
const trDate = d => (d ? d.split('-').reverse().join('.') : '—');
const modeDate = rows => { const n = {}; rows.forEach(r => { if (r.arrival) n[r.arrival] = (n[r.arrival] || 0) + 1; }); return Object.keys(n).sort((a, b) => n[b] - n[a])[0] || null; };

const LIST = 'id,created_at,created_by,kontrol_tarihi,status';
const BADGE = { acik: 'is-info', bekliyor: 'is-new', geri: 'is-late', onaylandi: 'is-ok' };

export function KayitScreen({ c, initialId = null }) {
  const [sessions, setSessions] = useState(null); const [active, setActive] = useState(initialId); const [err, setErr] = useState('');
  const [twoPerson, setTwoPerson] = useState(true);
  const load = useCallback(async () => {
    const { data, error } = await supabase.from('kb_sessions').select(LIST).neq('status', 'iptal').order('created_at', { ascending: false }).limit(10); // iptaller yalnızca tarih aramasında görünür
    if (error) setErr(`${errText(error)} (migration_v46.sql çalıştırıldı mı?)`); else setSessions(data);
  }, []);
  useEffect(() => {
    load(); // eslint-disable-line react-hooks/set-state-in-effect -- veri yükleme; sonuç state’e yazılır
    supabase.from('checkin_settings').select('value').eq('key', 'istisna_iki_kisi').maybeSingle().then(({ data }) => { if (data) setTwoPerson(data.value !== false); });
  }, [load]);
  if (err) return <Msg>{err}</Msg>;
  if (!sessions) return <Loading />;
  if (active) return <Session c={c} id={active} twoPerson={twoPerson} onBack={() => { setActive(null); load(); }} />;
  return <Start c={c} sessions={sessions} onOpen={setActive} />;
}

function Start({ c, sessions, onOpen }) {
  const [xl, setXl] = useState(null); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const open = sessions.filter(s => s.status === 'acik');
  const [date, setDate] = useState(''); const [found, setFound] = useState(null);
  useEffect(() => {
    setFound(null); // eslint-disable-line react-hooks/set-state-in-effect -- tarih değişince arama sonucu sıfırlanır
    if (!date) return;
    let live = true;
    supabase.from('kb_sessions').select(LIST).eq('kontrol_tarihi', date).order('created_at', { ascending: false })
      .then(({ data, error }) => { if (!live) return; if (error) toast(errText(error), { error: true }); setFound(data || []); });
    return () => { live = false; };
  }, [date]);
  const list = date ? found : sessions;
  const create = async () => {
    setBusy(true); setErr('');
    try {
      const { rows } = parsePms(await readWorkbook(await xl.arrayBuffer()), { required: ['room', 'guests'] });
      const date = modeDate(rows);
      if (open.some(s => s.kontrol_tarihi === date) && !(await ask({ title: 'Aynı tarihte açık vardiya var', body: 'Yeni bir oturum açmak yerine mevcut oturuma katılmanız önerilir. Yine de yeni oturum açılsın mı?' }))) { setBusy(false); return; }
      const pms = rows.map(r => ({ room_no: r.room_no, guests: r.guests, agency: r.agency, arrival: r.arrival, departure: r.departure, phone: r.phone }));
      const { data, error } = await supabase.from('kb_sessions').insert({ created_by: c.me.id, kontrol_tarihi: date, pms }).select('id').single();
      if (error) throw error;
      onOpen(data.id);
    } catch (e) { setErr(e.message || errText(e)); } finally { setBusy(false); }
  };
  return (<>
    <div className="card">
      <h2 style={{ marginTop: 0 }}>Yeni vardiya oturumu</h2>
      <Field label="PMS giriş listesi (.xlsx)" hint="Giriş yapan odaların listesi. Aynı listeyi vardiyadaki tüm resepsiyonistler ortak kullanır."><input type="file" accept={XLSX} onChange={e => setXl(e.target.files[0] || null)} disabled={busy} /></Field>
      <Msg>{err}</Msg>
      <button type="button" className="btn" disabled={!xl || busy || !c.can('checkin', 'add')} onClick={create}>{busy ? 'Hazırlanıyor…' : 'Oturumu başlat'}</button>
    </div>
    <h2>Oturumlar</h2>
    <div className="toolbar">
      <DateInput aria-label="Tarihe göre ara" value={date} onChange={e => setDate(e.target.value)} />
      {date ? <button type="button" className="btn ghost sm" onClick={() => setDate('')}>Son 10 oturuma dön</button> : <span className="meta">Son 10 oturum. Eskiler için tarih seçin.</span>}
    </div>
    {!list ? <Loading /> : !list.length ? (date
      ? <Empty title="Oturum bulunamadı">{trDate(date)} tarihinde oturum yok.</Empty>
      : <Empty title="Oturum yok">PMS listesini yükleyerek oturum başlatın.</Empty>) : (
      <table className="rtable"><thead><tr><th>Tarih</th><th>Başlatan</th><th>Oluşturulma</th><th>Durum</th><th /></tr></thead><tbody>
        {list.map(s => (<tr key={s.id}><td className="lead">{trDate(s.kontrol_tarihi)}</td><td data-label="Başlatan">{c.names[s.created_by] || '—'}</td><td data-label="Oluşturulma">{fmtDT(s.created_at)}</td>
          <td data-label="Durum"><span className={`badge ${BADGE[s.status] || ''}`}>{DURUM[s.status]}</span></td>
          <td className="act"><button type="button" className="btn sm" onClick={() => onOpen(s.id)}>{s.status === 'acik' || s.status === 'geri' ? 'Devam et' : 'Görüntüle'}</button></td></tr>))}
      </tbody></table>)}
  </>);
}

function Session({ c, id, twoPerson, onBack }) {
  const [sess, setSess] = useState(null); const [entries, setEntries] = useState([]); const [tab, setTab] = useState('kontrol');
  const [why, setWhy] = useState(null); // iptal sebebi kutusu (null = kapalı)
  const refresh = useCallback(async () => {
    const [s, e] = await Promise.all([supabase.from('kb_sessions').select('*').eq('id', id).single(), supabase.from('kb_entries').select('*').eq('session_id', id).order('created_at', { ascending: false })]);
    if (s.error || e.error) { toast(errText(s.error || e.error), { error: true }); return; }
    setSess(s.data); setEntries(e.data);
  }, [id]);
  useEffect(() => { refresh(); const t = setInterval(() => { if (!document.hidden) refresh(); }, 15000); return () => clearInterval(t); }, [refresh]); // eslint-disable-line react-hooks/set-state-in-effect -- açılışta ve 15 saniyede bir yenileme; vardiyadaki diğer kullanıcıların kayıtları görünsün
  if (!sess) return <Loading />;
  const closed = !['acik', 'geri'].includes(sess.status); // geri gönderilen oturum yeniden düzenlenir
  const rec = reconcile(sess.pms, entries);
  const boss = !!c.isMgr; // yönetici, manager, süpervizör
  const canFinish = (!closed || sess.status === 'kapali') && c.can('checkin', 'add') && (boss || sess.created_by === c.me.id);
  const blocked = rec.openExceptions.length > 0;
  const pdf = () => savePdf(kayitReport({ sess, entries, rec, nameOf: u => c.names[u] || '—' }));
  const finish = async () => {
    const body = rec.missing.length ? `${rec.missing.length} PMS odası için onaylı kayıt belgesi yok. Oturum yine de bitirilip onaya gönderilsin mi?` : 'Oturum kapanır ve yönetici onayına gider.';
    if (!(await ask({ title: 'Oturum bitirilsin mi?', body, confirm: 'Bitir ve onaya gönder' }))) return;
    const { error } = await supabase.rpc('onaya_gonder', { p_tur: 'kayit', p_id: sess.id });
    if (error) { toast(errText(error), { error: true }); return; }
    toast('Oturum onaya gönderildi.'); refresh();
  };
  const cancel = async () => {
    if (!why.trim()) return;
    const { error } = await supabase.rpc('kontrol_iptal', { p_tur: 'kayit', p_id: sess.id, p_not: why.trim() });
    if (error) { toast(errText(error), { error: true }); return; }
    toast('Oturum iptal edildi.'); setWhy(null); refresh();
  };
  return (<>
    <div className="toolbar">
      <button type="button" className="btn ghost sm" onClick={onBack}>← Oturumlar</button>
      <strong>{trDate(sess.kontrol_tarihi)}</strong>
      <span className="badge">{DURUM[sess.status]}</span>
      <span className="meta">{rec.confirmed}/{rec.total} oda onaylandı · {rec.openExceptions.length} açık istisna</span>
    </div>
    <div className="toolbar">
      {canFinish && <button type="button" className="btn" disabled={blocked} onClick={finish}>Bitir ve onaya gönder</button>}
      {boss && !closed && why === null && <button type="button" className="btn ghost" onClick={() => setWhy('')}>Oturumu iptal et</button>}
      <button type="button" className="btn ghost" onClick={pdf}>PDF indir</button>
    </div>
    {why !== null && !closed && (<div className="card inline">
      <input autoFocus aria-label="İptal sebebi" placeholder="İptal sebebi (zorunlu)" maxLength={300} value={why} onChange={e => setWhy(e.target.value)} style={{ minWidth: 240 }} />
      <button type="button" className="btn" disabled={!why.trim()} onClick={cancel}>İptali onayla</button>
      <button type="button" className="btn ghost" onClick={() => setWhy(null)}>Vazgeç</button>
    </div>)}
    {canFinish && blocked && <p className="notice is-warn">Bitirmek için {rec.openExceptions.length} açık istisnayı kapatın. <button type="button" className="btn ghost sm" onClick={() => setTab('mutabakat')}>Göster</button></p>}
    <OnayBar c={c} tur="kayit" id={sess.id} rec={sess} who={[sess.created_by, sess.submitted_by, ...entries.map(e => e.created_by)]} onDone={refresh} />
    <div className="toolbar">
      <Segmented label="Bölüm" value={tab} onChange={setTab} options={[['kontrol', 'Kontrol'], ['mutabakat', 'Mutabakat'], ['kayit', 'Kayıtlar']]} />
    </div>
    {tab === 'kontrol' && (closed ? <div className="notice">Bu oturum bitirilmiş veya iptal edilmiş; yeni kayıt eklenemez.</div> : <Check c={c} sess={sess} onSaved={refresh} />)}
    {tab === 'mutabakat' && <Reconcile c={c} sess={sess} rec={rec} closed={closed} twoPerson={twoPerson} onChanged={refresh} />}
    {tab === 'kayit' && <Log c={c} entries={entries} />}
  </>);
}

function Check({ c, sess, onSaved }) {
  const [room, setRoom] = useState(''); const [name, setName] = useState('');
  const [res, setRes] = useState(null); const [same, setSame] = useState(false);
  const [keyGiven, setKeyGiven] = useState(''); const [note, setNote] = useState(''); const [busy, setBusy] = useState(false);
  const roomRef = useRef(null);
  const reset = () => { setRoom(''); setName(''); setRes(null); setSame(false); setKeyGiven(''); setNote(''); roomRef.current?.focus(); };
  const check = e => { e.preventDefault(); setSame(false); setKeyGiven(''); setRes(verifyEntry({ room, name }, sess.pms)); };
  const save = async tur => {
    setBusy(true);
    try {
      const row = { session_id: sess.id, created_by: c.me.id, tur, oda_no: room.trim(), girilen_isim: name.trim(), pms_isim: res.matched || null, sonuc: res.sonuc, note: note.trim() };
      if (tur === 'istisna') Object.assign(row, { durum: 'acik', anahtar_verildi: res.sonuc === 'listede_yok' ? keyGiven === 'evet' : null });
      const { data, error } = await supabase.from('kb_entries').insert(row).select('id');
      if (error || !data?.length) throw error || new Error('Kaydedilemedi.');
      toast(tur === 'onay' ? `Oda ${room.trim()} onaylandı.` : 'İstisna kaydedildi.');
      reset(); onSaved();
    } catch (e) { toast(errText(e), { error: true }); } finally { setBusy(false); }
  };
  const r = res && res.sonuc !== 'hata' ? res : null;
  return (<>
    <form className="card" onSubmit={check}>
      <div className="inline" style={{ alignItems: 'flex-end' }}>
        <Field label="Oda no (belgedeki)"><input ref={roomRef} autoFocus value={room} onChange={e => { setRoom(e.target.value); setRes(null); }} style={{ width: 110 }} inputMode="text" /></Field>
        <Field label="Soyisim (belgedeki)"><input value={name} onChange={e => { setName(e.target.value); setRes(null); }} style={{ minWidth: 260 }} /></Field>
        <button className="btn" disabled={!room.trim() || !name.trim()}>Kontrol et</button>
      </div>
      <p className="meta">Oda numarası ve soyismi girin, odadaki tüm isimleri kontrol ederek onaylayın.</p>
      {res?.sonuc === 'hata' && <Msg>{res.message}</Msg>}
    </form>
    {r && (<div className="card" style={{ borderLeft: `6px solid ${COLOR[r.sonuc]}` }} aria-live="polite">
      <h2 style={{ marginTop: 0, color: COLOR[r.sonuc] }}>{LABEL[r.sonuc]}</h2>
      <p>{r.message}</p>
      <table><thead><tr><th /><th>Belgedeki</th><th>PMS</th></tr></thead><tbody>
        <tr><td>Oda</td><td style={{ fontSize: '1.2em' }}><b>{room.trim()}</b></td><td style={{ fontSize: '1.2em' }}><b>{r.pmsRow ? r.pmsRow.room_no : '—'}</b></td></tr>
        <tr><td>İsim</td><td style={{ fontSize: '1.2em' }}><b>{name.trim()}</b></td><td style={{ fontSize: '1.2em' }}><b>{r.pmsNames.length ? r.pmsNames.map((n, i) => <div key={i}>{n}</div>) : '—'}</b></td></tr>
      </tbody></table>
      {r.pmsRow && (r.pmsRow.phone === undefined
        ? <p className="notice is-warn">Yüklenen PMS listesinde telefon sütunu yok; telefon kontrol edilemedi.</p>
        : noPhone(r.pmsRow.phone)
          ? !isCasino(r.pmsRow.agency) && <p className="notice is-warn" role="alert"><b>Telefon numarası yok.</b> Misafirden alıp PMS'e girin.</p>
          : <p>Telefon: <b style={{ fontSize: '1.2em' }}>{r.pmsRow.phone}</b></p>)}
      {r.suggestions.length > 0 && (<p>PMS'te bu isme yakın kayıtlar: {r.suggestions.map((x, i) => (<button type="button" key={i} className="btn ghost sm" style={{ marginRight: 6 }} onClick={() => { setRoom(x.room_no); setRes(verifyEntry({ room: x.room_no, name }, sess.pms)); }}>{x.room_no} · {x.name}</button>))}</p>)}
      {r.sonuc === 'uyumlu' && <button type="button" className="btn" disabled={busy} onClick={() => save('onay')}>Onayla</button>}
      {r.sonuc === 'benzer' && (<div className="inline">
        <label className="inline"><input type="checkbox" checked={same} onChange={e => setSame(e.target.checked)} /> İki ismi karşılaştırdım, aynı kişi.</label>
        <button type="button" className="btn" disabled={!same || busy} onClick={() => save('onay')}>Onayla</button></div>)}
      {r.sonuc === 'listede_yok' && (<div>
        <div className="notice is-warn" role="alert"><b>Check-in yapıldı mı?</b> Oda numarası ve isim PMS giriş listesinde yok. Anahtar verildiyse PMS'te check-in yapılmalıdır. Kayıt, başka bir kullanıcı kapatana kadar açık kalır.</div>
        <div className="inline">
          <label className="inline">Anahtar verildi mi?
            <select value={keyGiven} onChange={e => setKeyGiven(e.target.value)}><option value="">Seçin</option><option value="evet">Evet</option><option value="hayir">Hayır</option></select></label>
          <input placeholder="Not (isteğe bağlı)" maxLength={300} value={note} onChange={e => setNote(e.target.value)} style={{ minWidth: 220 }} />
          <button type="button" className="btn ghost" disabled={!keyGiven || busy} onClick={() => save('istisna')}>İstisna olarak kaydet</button></div></div>)}
      {r.sonuc === 'farkli' && (<div>
        <p className="meta">Bu kayıt onaylanamaz. Oda numarasını ve ismi belgeyle tekrar karşılaştırın; öneri düğmelerinden doğru odayı seçebilirsiniz. Çözemezseniz sorunlu olarak kaydedin, başka bir kullanıcı kapatana kadar açık kalır.</p>
        <div className="inline">
          <input placeholder="Not (isteğe bağlı)" maxLength={300} value={note} onChange={e => setNote(e.target.value)} style={{ minWidth: 220 }} />
          <button type="button" className="btn ghost" disabled={busy} onClick={() => save('istisna')}>Sorunlu olarak kaydet</button></div></div>)}
    </div>)}
  </>);
}

function Reconcile({ c, rec, closed, twoPerson, onChanged }) {
  const [how, setHow] = useState({}); const [notes, setNotes] = useState({});
  const resolve = async e => {
    const { data, error } = await supabase.from('kb_entries').update({ durum: 'kapandi', closed_by: c.me.id, closed_at: new Date().toISOString(), kapatma_notu: `${how[e.id]}${notes[e.id] ? ': ' + notes[e.id] : ''}` }).eq('id', e.id).select('id');
    if (error || !data?.length) { toast(error ? errText(error) : 'Kapatılamadı.', { error: true }); return; }
    toast('İstisna kapatıldı.'); onChanged();
  };
  return (<>
    <div className="card">
      <p><b>{rec.confirmed}</b> / {rec.total} oda onaylandı. Belgesi onaylanmamış: <b>{rec.missing.length}</b>. Açık istisna: <b>{rec.openExceptions.length}</b>.</p>
    </div>
    <h2>Açık istisnalar (belge var, PMS'te yok veya isim farklı)</h2>
    {!rec.openExceptions.length ? <p className="meta">Açık istisna yok.</p> : (
      <table className="rtable"><thead><tr><th>Oda</th><th>Belgedeki isim</th><th>Sonuç</th><th>Anahtar</th><th>Kaydeden</th><th>Kapat</th></tr></thead><tbody>
        {rec.openExceptions.map(e => {
          const own = twoPerson && e.created_by === c.me.id;
          return (<tr key={e.id}><td className="lead">Oda {e.oda_no}</td><td data-label="Belgedeki isim"><span>{e.girilen_isim}{e.note && <span className="meta block">{e.note}</span>}</span></td><td data-label="Sonuç">{LABEL[e.sonuc]}</td>
            <td data-label="Anahtar">{e.anahtar_verildi === null ? '—' : e.anahtar_verildi ? 'Verildi' : 'Verilmedi'}</td><td data-label="Kaydeden"><span>{c.names[e.created_by] || '—'}<span className="meta block">{fmtDT(e.created_at)}</span></span></td>
            <td className="act">{closed ? '—' : own ? <span className="meta">Başka bir kullanıcı kapatmalı</span> : (<span className="inline">
              <select aria-label="Çözüm" value={how[e.id] || ''} onChange={ev => setHow({ ...how, [e.id]: ev.target.value })}><option value="">Çözüm seçin</option><option>PMS'te check-in yapıldı</option><option>İptal / anahtar geri alındı</option><option>Diğer</option></select>
              <input aria-label="Not" placeholder="Not" maxLength={200} value={notes[e.id] || ''} onChange={ev => setNotes({ ...notes, [e.id]: ev.target.value })} />
              <button type="button" className="btn sm" disabled={!how[e.id]} onClick={() => resolve(e)}>Kapat</button></span>)}</td></tr>);
        })}
      </tbody></table>)}
    <h2>Belgesi onaylanmamış PMS odaları</h2>
    {!rec.missing.length ? <p className="meta">Tüm PMS odaları için onaylı belge var.</p> : (
      <table className="rtable"><thead><tr><th>Oda</th><th>Misafirler</th><th>Acenta</th></tr></thead><tbody>
        {rec.missing.map(r => <tr key={r.room_no}><td className="lead">Oda {r.room_no}</td><td data-label="Misafirler">{r.guests}</td><td data-label="Acenta">{r.agency}</td></tr>)}
      </tbody></table>)}
  </>);
}

function Log({ c, entries }) {
  if (!entries.length) return <Empty title="Kayıt yok">Onaylar ve istisnalar burada listelenir.</Empty>;
  return (<table className="rtable"><thead><tr><th>Oda · Tür</th><th>Saat</th><th>Kullanıcı</th><th>Belgedeki isim</th><th>PMS ismi</th><th>Sonuç</th><th>Durum</th></tr></thead><tbody>
    {entries.map(e => (<tr key={e.id}><td className="lead">Oda {e.oda_no} · {e.tur === 'onay' ? 'Onay' : 'İstisna'}</td><td data-label="Saat">{fmtDT(e.created_at)}</td><td data-label="Kullanıcı">{c.names[e.created_by] || '—'}</td><td data-label="Belgedeki isim">{e.girilen_isim}</td><td data-label="PMS ismi">{e.pms_isim || '—'}</td><td data-label="Sonuç">{LABEL[e.sonuc]}</td>
      <td data-label="Durum">{e.tur === 'istisna' ? (e.durum === 'acik' ? 'Açık' : `Kapandı: ${e.kapatma_notu || ''} (${c.names[e.closed_by] || ''})`) : ''}</td></tr>))}
  </tbody></table>);
}
