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
import { savePdf } from './pdfsave';
import { vardiyaListesi } from '../lib/kontrol/vardiya';
import { kayitIlerleme } from '../lib/kontrol/durum';
import { KontrolBaslik, KontrolGecmisi, BitirModal, Filtre, AyniTarih, ayniTarihKaydi, VardiyaSec, TUR_ADI, iptalEt } from './kontrol-ortak';
import { OnayBar } from './onaybar';
import { toast, errText, Field, Msg, Loading, Empty } from './ui';

const XLSX = '.xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const COLOR = { uyumlu: 'var(--ok)', benzer: 'var(--sap)', farkli: 'var(--late)', listede_yok: 'var(--late)' };
const LABEL = { uyumlu: '✅ Uyumlu', benzer: '⚠️ Benzer / kısmi', farkli: '❌ Farklı kişi', listede_yok: '❌ Listede yok' };
const modeDate = rows => { const n = {}; rows.forEach(r => { if (r.arrival) n[r.arrival] = (n[r.arrival] || 0) + 1; }); return Object.keys(n).sort((a, b) => n[b] - n[a])[0] || null; };

export function KayitScreen({ c, initialId = null, istenen = null, onBack }) {
  const [active, setActive] = useState(initialId);
  const [twoPerson, setTwoPerson] = useState(true);
  useEffect(() => {
    supabase.from('checkin_settings').select('value').eq('key', 'istisna_iki_kisi').maybeSingle().then(({ data }) => { if (data) setTwoPerson(data.value !== false); });
  }, []);
  if (active) return <Session c={c} id={active} twoPerson={twoPerson} onBack={onBack} />;
  return <Start c={c} istenen={istenen} onOpen={setActive} onBack={onBack} />;
}

function Start({ c, istenen, onOpen, onBack }) {
  const [xl, setXl] = useState(null); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const [sor, setSor] = useState(null); // aynı tarihte açık kontrol sorusu
  const [v, setV] = useState(() => vardiyaListesi(istenen).secili);
  const insert = async ({ date, pms }) => {
    const { data, error } = await supabase.from('kb_sessions').insert({ created_by: c.me.id, kontrol_tarihi: date, pms, vardiya_gunu: v.gun, vardiya: v.vardiya }).select('id').single();
    if (error) throw error;
    onOpen(data.id);
  };
  const run = async fn => { setBusy(true); setErr(''); try { await fn(); } catch (e) { setErr(e.message || errText(e)); } finally { setBusy(false); } };
  const create = () => run(async () => {
    const { rows } = parsePms(await readWorkbook(await xl.arrayBuffer()), { required: ['room', 'guests'] });
    const date = modeDate(rows);
    const pms = rows.map(r => ({ room_no: r.room_no, guests: r.guests, agency: r.agency, arrival: r.arrival, departure: r.departure, phone: r.phone }));
    const onceki = await ayniTarihKaydi('kayit', date, v);
    if (onceki) setSor({ ...onceki, date, pms }); else await insert({ date, pms });
  });
  return (<>
    <div className="toolbar"><button type="button" className="btn ghost sm" onClick={onBack}>← Kontroller</button><strong>{TUR_ADI.kayit}</strong></div>
    <div className="card">
      <h2 style={{ marginTop: 0 }}>Yeni kontrol</h2>
      <Field label="PMS giriş listesi (.xlsx)" hint="Giriş yapan odaların listesi. Aynı listeyi vardiyadaki tüm resepsiyonistler ortak kullanır."><input type="file" accept={XLSX} onChange={e => setXl(e.target.files[0] || null)} disabled={busy} /></Field>
      <VardiyaSec value={v} onChange={setV} />
      <Msg>{err}</Msg>
      <button type="button" className="btn" disabled={!xl || busy || !c.can('checkin', 'add')} onClick={create}>{busy ? 'Hazırlanıyor…' : 'Kontrolü başlat'}</button>
    </div>
    {sor && <AyniTarih tarih={sor.date} kayit={sor.kayit} ayniVardiya={sor.ayniVardiya} ad={c.names[sor.kayit.created_by]} onClose={() => setSor(null)} onKatil={() => onOpen(sor.kayit.id)} onYeni={() => { const x = sor; setSor(null); run(() => insert(x)); }} />}
    <KontrolGecmisi tur="kayit" c={c} onOpen={onOpen} />
  </>);
}

function Session({ c, id, twoPerson, onBack }) {
  const [sess, setSess] = useState(null); const [entries, setEntries] = useState([]);
  const [show, setShow] = useState('open'); const [q, setQ] = useState(''); const [bitir, setBitir] = useState(false);
  const refresh = useCallback(async () => {
    const [s, e] = await Promise.all([supabase.from('kb_sessions').select('*').eq('id', id).single(), supabase.from('kb_entries').select('*').eq('session_id', id).order('created_at', { ascending: false })]);
    if (s.error || e.error) { toast(errText(s.error || e.error), { error: true }); return; }
    setSess(s.data); setEntries(e.data);
  }, [id]);
  useEffect(() => { refresh(); const t = setInterval(() => { if (!document.hidden) refresh(); }, 15000); return () => clearInterval(t); }, [refresh]); // eslint-disable-line react-hooks/set-state-in-effect -- açılışta ve 15 saniyede bir yenileme; vardiyadaki diğer kullanıcıların kayıtları görünsün
  if (!sess) return <Loading />;
  const closed = !['acik', 'geri'].includes(sess.status); // geri gönderilen oturum yeniden düzenlenir
  const rec = reconcile(sess.pms, entries);
  const il = kayitIlerleme(rec);
  const boss = !!c.isMgr; // yönetici, manager, süpervizör
  const canFinish = (!closed || sess.status === 'kapali') && c.can('checkin', 'add') && (boss || sess.created_by === c.me.id);
  const blocked = rec.openExceptions.length > 0;
  const pdf = () => savePdf(kayitReport({ sess, entries, rec, nameOf: u => c.names[u] || '—' }));
  const send = async () => {
    const { error } = await supabase.rpc('onaya_gonder', { p_tur: 'kayit', p_id: sess.id });
    if (error) { toast(errText(error), { error: true }); return; }
    toast('Kontrol onaya gönderildi.'); setBitir(false); refresh();
  };
  const cancel = async sebep => { const ok = await iptalEt('kayit', sess.id, sebep); if (ok) refresh(); return ok; };
  return (<>
    <KontrolBaslik tur="kayit" tarih={sess.kontrol_tarihi} status={sess.status} tamam={il.tamam} toplam={il.toplam} onBack={onBack}
      onBitir={canFinish ? () => setBitir(true) : null} bitirKapali={blocked} onPdf={pdf} onIptal={boss && !closed ? cancel : null} />
    {canFinish && blocked && <p className="notice is-warn">Bitirmek için {rec.openExceptions.length} açık istisnayı kapatın.</p>}
    {bitir && <BitirModal tamam={il.tamam} onClose={() => setBitir(false)} onGonder={send}
      acik={il.acik.map(r => ({ key: r.room_no, ad: `Oda ${r.room_no} · ${r.guests}` }))} />}
    <OnayBar c={c} tur="kayit" id={sess.id} rec={sess} who={[sess.created_by, sess.submitted_by, ...entries.map(e => e.created_by)]} onDone={refresh} />
    {!closed && <Check c={c} sess={sess} onSaved={refresh} />}
    <Filtre show={show} onShow={setShow} q={q} onQ={setQ} label="Oda no veya isim ara" />
    <Odalar c={c} sess={sess} rec={rec} show={show} q={q} closed={closed} twoPerson={twoPerson} onChanged={refresh} />
    <details style={{ marginTop: 'var(--s3)' }}><summary>İşlem geçmişi ({entries.length})</summary><Log c={c} entries={entries} /></details>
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

/* Oda listesi: açık istisnalar ve onaysız odalar "Açık", onaylananlar "Tamam". İstisna buradan kapatılır */
function Odalar({ c, sess, rec, show, q, closed, twoPerson, onChanged }) {
  const [how, setHow] = useState({}); const [notes, setNotes] = useState({});
  const resolve = async e => {
    const { data, error } = await supabase.from('kb_entries').update({ durum: 'kapandi', closed_by: c.me.id, closed_at: new Date().toISOString(), kapatma_notu: `${how[e.id]}${notes[e.id] ? ': ' + notes[e.id] : ''}` }).eq('id', e.id).select('id');
    if (error || !data?.length) { toast(error ? errText(error) : 'Kapatılamadı.', { error: true }); return; }
    toast('İstisna kapatıldı.'); onChanged();
  };
  const match = (...v) => !q.trim() || v.some(x => String(x || '').toLowerCase().includes(q.trim().toLowerCase()));
  const missing = new Set(rec.missing.map(r => r.room_no));
  const odalar = [...new Map(sess.pms.map(r => [r.room_no, r])).values()];
  const istisna = show === 'done' ? [] : rec.openExceptions.filter(e => match(e.oda_no, e.girilen_isim));
  const rows = odalar.filter(r => (show === 'all' || (show === 'open') === missing.has(r.room_no)) && match(r.room_no, r.guests));
  if (!rows.length && !istisna.length) return <Empty title={show === 'open' ? 'Açık oda yok' : 'Kayıt yok'}>{show === 'open' ? 'Tüm PMS odaları için onaylı belge var.' : 'Filtreye uyan oda yok.'}</Empty>;
  return (<table className="rtable"><thead><tr><th>Oda</th><th>Durum</th><th>Misafirler</th><th>Ayrıntı</th><th /></tr></thead><tbody>
    {istisna.map(e => {
      const own = twoPerson && e.created_by === c.me.id;
      return (<tr key={e.id}><td className="lead">Oda {e.oda_no}</td><td data-label="Durum"><span className="badge is-late">Açık istisna</span></td>
        <td data-label="Misafirler">{e.girilen_isim}</td>
        <td data-label="Ayrıntı"><span>{LABEL[e.sonuc]}{e.anahtar_verildi !== null && ` · Anahtar ${e.anahtar_verildi ? 'verildi' : 'verilmedi'}`}{e.note && ` · ${e.note}`}<span className="meta block">{c.names[e.created_by] || '—'} · {fmtDT(e.created_at)}</span></span></td>
        <td className="act">{closed ? '—' : own ? <span className="meta">Başka bir kullanıcı kapatmalı</span> : (<span className="inline">
          <select aria-label="Çözüm" value={how[e.id] || ''} onChange={ev => setHow({ ...how, [e.id]: ev.target.value })}><option value="">Çözüm seçin</option><option>PMS'te check-in yapıldı</option><option>İptal / anahtar geri alındı</option><option>Diğer</option></select>
          <input aria-label="Not" placeholder="Not" maxLength={200} value={notes[e.id] || ''} onChange={ev => setNotes({ ...notes, [e.id]: ev.target.value })} />
          <button type="button" className="btn sm" disabled={!how[e.id]} onClick={() => resolve(e)}>Kapat</button></span>)}</td></tr>);
    })}
    {rows.map(r => (<tr key={r.room_no}><td className="lead">Oda {r.room_no}</td>
      <td data-label="Durum"><span className={`badge ${missing.has(r.room_no) ? 'is-info' : 'is-ok'}`}>{missing.has(r.room_no) ? 'Açık' : 'Tamam'}</span></td>
      <td data-label="Misafirler">{r.guests}</td><td data-label="Ayrıntı">{r.agency || '—'}</td><td className="act" /></tr>))}
  </tbody></table>);
}

function Log({ c, entries }) {
  if (!entries.length) return <Empty title="Kayıt yok">Onaylar ve istisnalar burada listelenir.</Empty>;
  return (<table className="rtable"><thead><tr><th>Oda · Tür</th><th>Saat</th><th>Kullanıcı</th><th>Belgedeki isim</th><th>PMS ismi</th><th>Sonuç</th><th>Durum</th></tr></thead><tbody>
    {entries.map(e => (<tr key={e.id}><td className="lead">Oda {e.oda_no} · {e.tur === 'onay' ? 'Onay' : 'İstisna'}</td><td data-label="Saat">{fmtDT(e.created_at)}</td><td data-label="Kullanıcı">{c.names[e.created_by] || '—'}</td><td data-label="Belgedeki isim">{e.girilen_isim}</td><td data-label="PMS ismi">{e.pms_isim || '—'}</td><td data-label="Sonuç">{LABEL[e.sonuc]}</td>
      <td data-label="Durum">{e.tur === 'istisna' ? (e.durum === 'acik' ? 'Açık' : `Kapandı: ${e.kapatma_notu || ''} (${c.names[e.closed_by] || ''})`) : ''}</td></tr>))}
  </tbody></table>);
}
