'use client';
/* Eksik Bilgi Kontrolü: PMS "Misafir Rezervasyonları" listesindeki eksik kimlik / kontak telefonu vardiya içinde takip edilir.
   Tamamlandı işaretlenenler bitirirken güncel raporla doğrulanır; sonra PDF rapor ve yönetici onayı (lib/onay.js). */
import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../lib/supabase';
import { readWorkbook } from '../lib/shiftplan';
import { fmtDT, opDayStr } from '../lib/util';
import { parsePms } from '../lib/checkin/pms';
import { findMissing, verifyCompleted } from '../lib/eksik/eksik';
import { eksikReport } from '../lib/eksik/report';
import { DURUM } from '../lib/onay';
import { savePdf } from './pdfsave';
import { OnayBar } from './onaybar';
import { ask, toast, errText, Field, Msg, Segmented, SearchBox, Loading, Empty, DateInput } from './ui';

const XLSX = '.xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const LIST = 'id,created_at,created_by,kontrol_tarihi,status';
const BADGE = { acik: 'is-info', bekliyor: 'is-new', geri: 'is-late', onaylandi: 'is-ok' };
const EKSIK = { kimlik: 'Kimlik', telefon: 'Telefon' };
const SONUC = { dolu: ['Doğrulandı', 'is-ok'], hala_eksik: ['Hâlâ eksik', 'is-late'], bulunamadi: ['Güncel raporda yok', 'is-late'] };
const DEFAULT_EXCLUDED = ['MICE', 'CASINO'];
const trDate = d => (d ? d.split('-').reverse().join('.') : '—');
const parseList = s => [...new Set(s.split(',').map(x => x.trim().toUpperCase()).filter(Boolean))];
// Kontrol tarihi: listede en çok görülen geliş tarihi (yoksa operasyon günü)
const modeDate = rows => { const n = {}; rows.forEach(r => { if (r.arrival) n[r.arrival] = (n[r.arrival] || 0) + 1; }); return Object.keys(n).sort((a, b) => n[b] - n[a])[0] || opDayStr(); };
const readRows = async file => parsePms(await readWorkbook(await file.arrayBuffer()), { required: ['room', 'guests'] }).rows;
const count = o => Object.entries(o).map(([k, v]) => `${k || 'Market yok'} ${v}`).join(', ') || '—';

export function EksikScreen({ c, initialId = null }) {
  const [sessions, setSessions] = useState(null); const [active, setActive] = useState(initialId); const [err, setErr] = useState('');
  const [excluded, setExcluded] = useState(DEFAULT_EXCLUDED);
  const load = useCallback(async () => {
    const { data, error } = await supabase.from('eb_sessions').select(LIST).neq('status', 'iptal').order('created_at', { ascending: false }).limit(10);
    if (error) setErr(`${errText(error)} (migration_v69.sql çalıştırıldı mı?)`); else setSessions(data);
  }, []);
  useEffect(() => {
    load(); // eslint-disable-line react-hooks/set-state-in-effect -- veri yükleme; sonuç state’e yazılır
    supabase.from('checkin_settings').select('value').eq('key', 'excluded_markets').maybeSingle().then(({ data }) => { if (Array.isArray(data?.value)) setExcluded(data.value); });
  }, [load]);
  if (err) return <Msg>{err}</Msg>;
  if (!sessions) return <Loading />;
  if (active) return <Session c={c} id={active} onBack={() => { setActive(null); load(); }} />;
  return <Start c={c} sessions={sessions} excluded={excluded} setExcluded={setExcluded} onOpen={setActive} />;
}

function Start({ c, sessions, excluded, setExcluded, onOpen }) {
  const [prev, setPrev] = useState(null); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const [text, setText] = useState(excluded.join(', ')); const [date, setDate] = useState(''); const [found, setFound] = useState(null);
  const edit = !!c.isMgr; // ayarı yalnızca yönetici / süpervizör değiştirir (RLS de aynısını zorlar)
  const [seen, setSeen] = useState(excluded); // ayar sonradan yüklenirse metin yenilenir
  if (seen !== excluded) { setSeen(excluded); setText(excluded.join(', ')); }
  useEffect(() => {
    setFound(null); // eslint-disable-line react-hooks/set-state-in-effect -- tarih değişince arama sonucu sıfırlanır
    if (!date) return;
    let live = true;
    supabase.from('eb_sessions').select(LIST).eq('kontrol_tarihi', date).order('created_at', { ascending: false })
      .then(({ data, error }) => { if (!live) return; if (error) toast(errText(error), { error: true }); setFound(data || []); });
    return () => { live = false; };
  }, [date]);
  const pick = async file => {
    setPrev(null); setErr('');
    if (!file) return;
    try { const rows = await readRows(file); setPrev({ rows, ...findMissing(rows, excluded) }); } catch (e) { setErr(e.message || errText(e)); }
  };
  const create = async () => {
    setBusy(true); setErr('');
    try {
      const { data, error } = await supabase.from('eb_sessions').insert({ created_by: c.me.id, kontrol_tarihi: modeDate(prev.rows), items: prev.items }).select('id').single();
      if (error) throw error;
      onOpen(data.id);
    } catch (e) { setErr(e.message || errText(e)); } finally { setBusy(false); }
  };
  const saveMarkets = async () => {
    const list = parseList(text);
    const { data, error } = await supabase.from('checkin_settings').upsert({ key: 'excluded_markets', value: list }, { onConflict: 'key' }).select('key');
    if (error || !data?.length) { toast(error ? errText(error) : 'Kaydedilemedi (yetki).', { error: true }); return; }
    setExcluded(list); toast('Market ayarı kaydedildi.');
  };
  const list = date ? found : sessions;
  return (<>
    <div className="card">
      <h2 style={{ marginTop: 0 }}>Yeni eksik bilgi oturumu</h2>
      <Field label="PMS Misafir Rezervasyonları (.xlsx)" hint="Eksik kimlik (TC ve pasaport boş) ve eksik kontak telefonu olan misafirler listelenir."><input type="file" accept={XLSX} onChange={e => pick(e.target.files[0] || null)} /></Field>
      {prev && <p className="meta">Kontrol edilen marketler: {count(prev.checked)} · Elenen: {count(prev.excluded)} · <b>{prev.items.length} kişide eksik bilgi var</b></p>}
      {prev && !prev.items.length && <div className="notice">Eksik kimlik veya telefon bulunan kayıt yok.</div>}
      <Msg>{err}</Msg>
      <button type="button" className="btn" disabled={!prev?.items.length || busy || !c.can('checkin', 'add')} onClick={create}>{busy ? 'Hazırlanıyor…' : 'Oturumu başlat'}</button>
    </div>
    <div className="card">
      <h2 style={{ marginTop: 0 }}>Kontrol edilmeyecek marketler</h2>
      <Field label="Market kodları" hint="Virgülle ayırın (örn. MICE, CASINO). Listede olmayan her market kontrol edilir; yeni market kodları kendiliğinden kontrole girer."><input value={text} disabled={!edit} onChange={e => setText(e.target.value)} /></Field>
      {edit ? <button type="button" className="btn" onClick={saveMarkets}>Kaydet</button> : <p className="meta">Ayarı yalnızca yönetici veya süpervizör değiştirebilir.</p>}
    </div>
    <h2>Oturumlar</h2>
    <div className="toolbar">
      <DateInput aria-label="Tarihe göre ara" value={date} onChange={e => setDate(e.target.value)} />
      {date ? <button type="button" className="btn ghost sm" onClick={() => setDate('')}>Son 10 oturuma dön</button> : <span className="meta">Son 10 oturum. Eskiler için tarih seçin.</span>}
    </div>
    {!list ? <Loading /> : !list.length ? <Empty title="Oturum yok">{date ? `${trDate(date)} tarihinde oturum yok.` : 'Excel listesini yükleyerek oturum başlatın.'}</Empty> : (
      <table className="rtable"><thead><tr><th>Tarih</th><th>Başlatan</th><th>Oluşturulma</th><th>Durum</th><th /></tr></thead><tbody>
        {list.map(s => (<tr key={s.id}><td className="lead">{trDate(s.kontrol_tarihi)}</td><td data-label="Başlatan">{c.names[s.created_by] || '—'}</td><td data-label="Oluşturulma">{fmtDT(s.created_at)}</td>
          <td data-label="Durum"><span className={`badge ${BADGE[s.status] || ''}`}>{DURUM[s.status]}</span></td>
          <td className="act"><button type="button" className="btn sm" onClick={() => onOpen(s.id)}>{s.status === 'acik' || s.status === 'geri' ? 'Devam et' : 'Görüntüle'}</button></td></tr>))}
      </tbody></table>)}
  </>);
}

function Session({ c, id, onBack }) {
  const [sess, setSess] = useState(null); const [entries, setEntries] = useState([]);
  const [drafts, setDrafts] = useState({}); const [q, setQ] = useState(''); const [show, setShow] = useState('all');
  const [fin, setFin] = useState(false); const [fresh, setFresh] = useState(null); const [busy, setBusy] = useState(false); const [why, setWhy] = useState(null);
  const refresh = useCallback(async () => {
    const [s, e] = await Promise.all([supabase.from('eb_sessions').select('*').eq('id', id).single(), supabase.from('eb_entries').select('*').eq('session_id', id)]);
    if (s.error || e.error) { toast(errText(s.error || e.error), { error: true }); return; }
    setSess(s.data); setEntries(e.data);
  }, [id]);
  useEffect(() => { refresh(); const t = setInterval(() => { if (!document.hidden) refresh(); }, 15000); return () => clearInterval(t); }, [refresh]); // eslint-disable-line react-hooks/set-state-in-effect -- açılışta ve 15 saniyede bir yenileme; vardiyadaki diğerlerinin işaretleri görünsün
  const by = useMemo(() => Object.fromEntries(entries.map(e => [e.satir_key, e])), [entries]);
  if (!sess) return <Loading />;
  const items = sess.items;
  const closed = !['acik', 'geri'].includes(sess.status);
  const boss = !!c.isMgr;
  const canEdit = !closed && c.can('checkin', 'add');
  const canFinish = canEdit && (boss || sess.created_by === c.me.id);
  const done = items.filter(i => by[i.key]?.tamamlandi).length;
  const res = Object.fromEntries((sess.guncel || []).map(g => [g.key, g]));
  const rows = items.filter(i => (show === 'all' || (show === 'done') === !!by[i.key]?.tamamlandi) && (!q.trim() || `${i.room_no} ${i.guest}`.toLowerCase().includes(q.trim().toLowerCase())));

  // Önce güncelle; satır yoksa ekle (RLS 0 satır döndürebilir, bu yüzden dönen satır sayılır)
  const saveEntry = async (key, patch) => {
    const cur = by[key];
    let ok = false;
    if (cur) {
      const { data, error } = await supabase.from('eb_entries').update(patch).eq('id', cur.id).select('id');
      if (error) { toast(errText(error), { error: true }); return; }
      ok = !!data?.length;
    }
    if (!ok) {
      const { data, error } = await supabase.from('eb_entries').insert({ session_id: id, satir_key: key, tamamlandi: false, neden: '', ...patch }).select('id');
      if (error && error.code === '23505') { // aynı anda başkası ekledi: güncelle
        const r = await supabase.from('eb_entries').update(patch).eq('session_id', id).eq('satir_key', key).select('id');
        ok = !error && !!r.data?.length;
      } else if (error) { toast(errText(error), { error: true }); return; } else ok = !!data?.length;
    }
    if (!ok) { toast('Kaydedilemedi (yetki veya oturum kapalı).', { error: true }); return; }
    setDrafts(d => { const n = { ...d }; delete n[key]; return n; });
    refresh();
  };
  const send = async () => {
    const { error } = await supabase.rpc('onaya_gonder', { p_tur: 'eksik', p_id: id });
    if (error) { toast(errText(error), { error: true }); return false; }
    toast('Oturum onaya gönderildi.'); setFin(false); setFresh(null); refresh(); return true;
  };
  const finish = async () => {
    if (done === 0) { // Tamamlandı kaydı yoksa güncel rapor gerekmez
      if (!(await ask({ title: 'Kontrol bitirilsin mi?', body: `${items.length} kişide eksik bilgi tamamlanmadı olarak kalır. Oturum yönetici onayına gider.`, confirm: 'Bitir ve onaya gönder' }))) return;
      await send(); return;
    }
    setFin(true);
  };
  const verify = async () => {
    setBusy(true);
    try {
      const { data: cur, error: ce } = await supabase.from('eb_entries').select('*').eq('session_id', id); // 15 sn'lik eski durum yerine anlık işaretler
      if (ce) throw ce;
      setEntries(cur);
      const out = verifyCompleted(items, cur, await readRows(fresh));
      const bad = out.filter(o => o.sonuc !== 'dolu').length;
      const body = bad ? `${bad} kişi güncel raporda hâlâ eksik veya listede yok. Yine de onaya gönderilsin mi? Onaylayan bunu raporda görür.` : 'Tamamlandı işaretlenen tüm kayıtlar güncel raporda doğrulandı.';
      if (!(await ask({ title: bad ? 'Doğrulanamayan kayıtlar var' : 'Güncel rapor doğrulandı', body, confirm: 'Onaya gönder' }))) return;
      const { data, error } = await supabase.from('eb_sessions').update({ guncel: out }).eq('id', id).select('id');
      if (error || !data?.length) { toast(error ? errText(error) : 'Kaydedilemedi (yetki).', { error: true }); return; }
      await send();
    } catch (e) { toast(e.message || errText(e), { error: true }); } finally { setBusy(false); }
  };
  const cancel = async () => {
    const { error } = await supabase.rpc('kontrol_iptal', { p_tur: 'eksik', p_id: id, p_not: why.trim() });
    if (error) { toast(errText(error), { error: true }); return; }
    toast('Oturum iptal edildi.'); setWhy(null); refresh();
  };
  const pdf = () => savePdf(eksikReport({ sess, items, entries, nameOf: u => c.names[u] || '—' }));
  return (<>
    <div className="toolbar">
      <button type="button" className="btn ghost sm" onClick={onBack}>← Oturumlar</button>
      <strong>{trDate(sess.kontrol_tarihi)}</strong>
      <span className="badge">{DURUM[sess.status]}</span>
      <span className="meta">{done}/{items.length} tamamlandı</span>
    </div>
    <div className="toolbar">
      {canFinish && <button type="button" className="btn" disabled={busy} onClick={finish}>Kontrolü bitir</button>}
      {boss && !closed && why === null && <button type="button" className="btn ghost" onClick={() => setWhy('')}>Oturumu iptal et</button>}
      <button type="button" className="btn ghost" onClick={pdf}>PDF indir</button>
    </div>
    {why !== null && !closed && (<div className="card inline">
      <input autoFocus aria-label="İptal sebebi" placeholder="İptal sebebi (zorunlu)" maxLength={300} value={why} onChange={e => setWhy(e.target.value)} style={{ minWidth: 240 }} />
      <button type="button" className="btn" disabled={!why.trim()} onClick={cancel}>İptali onayla</button>
      <button type="button" className="btn ghost" onClick={() => setWhy(null)}>Vazgeç</button>
    </div>)}
    {fin && !closed && (<div className="card">
      <h2 style={{ marginTop: 0 }}>Güncel rapor</h2>
      <Field label="Güncel PMS Misafir Rezervasyonları (.xlsx)" hint="Tamamlandı işaretlediğiniz kayıtların raporda gerçekten dolu olup olmadığı kontrol edilir."><input type="file" accept={XLSX} onChange={e => setFresh(e.target.files[0] || null)} /></Field>
      <div className="inline">
        <button type="button" className="btn" disabled={!fresh || busy} onClick={verify}>{busy ? 'Kontrol ediliyor…' : 'Doğrula ve onaya gönder'}</button>
        <button type="button" className="btn ghost" onClick={() => { setFin(false); setFresh(null); }}>Vazgeç</button>
      </div>
    </div>)}
    <OnayBar c={c} tur="eksik" id={sess.id} rec={sess} who={[sess.created_by, sess.submitted_by, ...entries.map(e => e.updated_by)]} onDone={refresh} />
    <div className="toolbar">
      <Segmented label="Göster" value={show} onChange={setShow} options={[['all', 'Tümü'], ['open', 'Tamamlanmadı'], ['done', 'Tamamlandı']]} />
      <SearchBox value={q} onChange={setQ} label="Oda veya misafir ara" />
    </div>
    {!rows.length ? <Empty title="Kayıt yok">Bu filtreyle eşleşen kişi yok.</Empty> : (
      <table className="rtable"><thead><tr><th>Oda</th><th>Misafir</th><th>Market</th><th>Eksik</th><th>Tamamlandı</th><th>Neden eksik</th></tr></thead><tbody>
        {rows.map(i => { const e = by[i.key]; const r = res[i.key]; return (<tr key={i.key}>
          <td className="lead">{i.room_no}</td><td data-label="Misafir">{i.guest}</td><td data-label="Market">{i.market || '—'}</td>
          <td data-label="Eksik">{i.eksik.map(f => <span key={f} className="badge is-late">{EKSIK[f]}</span>)}{r && <span className={`badge ${SONUC[r.sonuc][1]}`}>{SONUC[r.sonuc][0]}</span>}</td>
          <td data-label="Tamamlandı"><input type="checkbox" aria-label={`${i.room_no} ${i.guest} tamamlandı`} checked={!!e?.tamamlandi} disabled={!canEdit} onChange={ev => saveEntry(i.key, { tamamlandi: ev.target.checked })} />{e?.tamamlandi && e.updated_by && <span className="meta"> {c.names[e.updated_by] || '—'}</span>}</td>
          <td data-label="Neden eksik"><input aria-label={`${i.room_no} neden eksik`} maxLength={300} value={drafts[i.key] ?? e?.neden ?? ''} disabled={!canEdit}
            onChange={ev => setDrafts(d => ({ ...d, [i.key]: ev.target.value }))} onBlur={() => { const v = (drafts[i.key] ?? e?.neden ?? '').trim(); if (i.key in drafts && v !== (e?.neden || '')) saveEntry(i.key, { neden: v }); else setDrafts(d => { const n = { ...d }; delete n[i.key]; return n; }); }} /></td>
        </tr>); })}
      </tbody></table>)}
  </>);
}
