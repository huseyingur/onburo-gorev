'use client';
/* Eksik Bilgi Kontrolü: PMS "Misafir Rezervasyonları" listesindeki eksik kimlik / kontak telefonu vardiya içinde takip edilir.
   Tamamlandı işaretlenenler bitirirken güncel raporla doğrulanır; sonra PDF rapor ve yönetici onayı (lib/onay.js). */
import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../lib/supabase';
import { readWorkbook } from '../lib/shiftplan';
import { opDayStr } from '../lib/util';
import { parsePms } from '../lib/checkin/pms';
import { findMissing, verifyCompleted } from '../lib/eksik/eksik';
import { eksikReport } from '../lib/eksik/report';
import { savePdf } from './pdfsave';
import { eksikIlerleme } from '../lib/kontrol/durum';
import { DEFAULT_EXCLUDED } from './kontrol-ayar';
import { KontrolBaslik, KontrolGecmisi, BitirModal, Filtre, AyniTarih, ayniTarihKaydi, VardiyaSec, TUR_ADI, iptalEt } from './kontrol-ortak';
import { OnayBar } from './onaybar';
import { vardiyaListesi } from '../lib/kontrol/vardiya';
import { toast, errText, Field, Msg, Loading, Empty } from './ui';

const XLSX = '.xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const EKSIK = { kimlik: 'Kimlik', telefon: 'Telefon' };
const SONUC = { dolu: ['Doğrulandı', 'is-ok'], hala_eksik: ['Hâlâ eksik', 'is-late'], bulunamadi: ['Güncel raporda yok', 'is-late'] };
// Kontrol tarihi: listede en çok görülen geliş tarihi (yoksa operasyon günü)
const modeDate = rows => { const n = {}; rows.forEach(r => { if (r.arrival) n[r.arrival] = (n[r.arrival] || 0) + 1; }); return Object.keys(n).sort((a, b) => n[b] - n[a])[0] || opDayStr(); };
const readRows = async file => parsePms(await readWorkbook(await file.arrayBuffer()), { required: ['room', 'guests'] }).rows;
const count = o => Object.entries(o).map(([k, v]) => `${k || 'Market yok'} ${v}`).join(', ') || '—';

export function EksikScreen({ c, initialId = null, istenen = null, onBack }) {
  const [active, setActive] = useState(initialId);
  if (active) return <Session c={c} id={active} onBack={onBack} />;
  return <Start c={c} istenen={istenen} onOpen={setActive} onBack={onBack} />;
}

function Start({ c, istenen, onOpen, onBack }) {
  const [prev, setPrev] = useState(null); const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const [excluded, setExcluded] = useState(DEFAULT_EXCLUDED); const [sor, setSor] = useState(null);
  const [v, setV] = useState(() => vardiyaListesi(istenen).secili);
  useEffect(() => {
    supabase.from('checkin_settings').select('value').eq('key', 'excluded_markets').maybeSingle().then(({ data }) => { if (Array.isArray(data?.value)) setExcluded(data.value); });
  }, []);
  const pick = async file => {
    setPrev(null); setErr('');
    if (!file) return;
    try { const rows = await readRows(file); setPrev({ rows, ...findMissing(rows, excluded) }); } catch (e) { setErr(e.message || errText(e)); }
  };
  const insert = async () => {
    setBusy(true); setErr('');
    try {
      const { data, error } = await supabase.from('eb_sessions').insert({ created_by: c.me.id, kontrol_tarihi: modeDate(prev.rows), items: prev.items, vardiya_gunu: v.gun, vardiya: v.vardiya }).select('id').single();
      if (error) throw error;
      onOpen(data.id);
    } catch (e) { setErr(e.message || errText(e)); } finally { setBusy(false); }
  };
  const create = async () => {
    const date = modeDate(prev.rows);
    setBusy(true); setErr(''); // çift tıklama iki oturum açmasın
    try {
      const onceki = await ayniTarihKaydi('eksik', date, v);
      if (onceki) { setSor({ ...onceki, date }); setBusy(false); } else await insert();
    } catch (e) { setErr(e.message || errText(e)); setBusy(false); }
  };
  return (<>
    <div className="toolbar"><button type="button" className="btn ghost sm" onClick={onBack}>← Kontroller</button><strong>{TUR_ADI.eksik}</strong></div>
    <div className="card">
      <h2 style={{ marginTop: 0 }}>Yeni kontrol</h2>
      <Field label="PMS Misafir Rezervasyonları (.xlsx)" hint="Eksik kimlik (TC ve pasaport boş) ve eksik kontak telefonu olan misafirler listelenir."><input type="file" accept={XLSX} onChange={e => pick(e.target.files[0] || null)} /></Field>
      {prev && <p className="meta">Kontrol edilen marketler: {count(prev.checked)} · Elenen: {count(prev.excluded)} · <b>{prev.items.length} kişide eksik bilgi var</b></p>}
      {prev && !prev.items.length && <div className="notice">Eksik kimlik veya telefon bulunan kayıt yok.</div>}
      <VardiyaSec value={v} onChange={setV} />
      <Msg>{err}</Msg>
      <button type="button" className="btn" disabled={!prev?.items.length || busy || !c.can('checkin', 'add')} onClick={create}>{busy ? 'Hazırlanıyor…' : 'Kontrolü başlat'}</button>
    </div>
    {sor && <AyniTarih tarih={sor.date} kayit={sor.kayit} ayniVardiya={sor.ayniVardiya} ad={c.names[sor.kayit.created_by]} onClose={() => setSor(null)} onKatil={() => onOpen(sor.kayit.id)} onYeni={() => { setSor(null); insert(); }} />}
    <KontrolGecmisi tur="eksik" c={c} onOpen={onOpen} />
  </>);
}

function Session({ c, id, onBack }) {
  const [sess, setSess] = useState(null); const [entries, setEntries] = useState([]);
  const [drafts, setDrafts] = useState({}); const [q, setQ] = useState(''); const [show, setShow] = useState('open');
  const [fin, setFin] = useState(false); const [fresh, setFresh] = useState(null); const [busy, setBusy] = useState(false); const [bitir, setBitir] = useState(false);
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
  const il = eksikIlerleme(items, entries, sess.guncel);
  const acikKeys = new Set(il.acik.map(i => i.key));
  const res = Object.fromEntries((sess.guncel || []).map(g => [g.key, g]));
  const rows = items.filter(i => (show === 'all' || (show === 'open') === acikKeys.has(i.key)) && (!q.trim() || `${i.room_no} ${i.guest}`.toLowerCase().includes(q.trim().toLowerCase())));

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
    if (error) { toast(errText(error), { error: true }); return; }
    toast('Kontrol onaya gönderildi.'); setBitir(false); refresh();
  };
  const finish = () => (done ? setFin(true) : setBitir(true)); // Tamamlandı kaydı varsa önce güncel rapor
  const verify = async () => {
    setBusy(true);
    try {
      const { data: cur, error: ce } = await supabase.from('eb_entries').select('*').eq('session_id', id); // 15 sn'lik eski durum yerine anlık işaretler
      if (ce) throw ce;
      const out = verifyCompleted(items, cur, await readRows(fresh));
      const { data, error } = await supabase.from('eb_sessions').update({ guncel: out }).eq('id', id).select('id');
      if (error || !data?.length) { toast(error ? errText(error) : 'Kaydedilemedi (yetki).', { error: true }); return; }
      await refresh(); setFin(false); setFresh(null); setBitir(true);
    } catch (e) { toast(e.message || errText(e), { error: true }); } finally { setBusy(false); }
  };
  const cancel = async sebep => { const ok = await iptalEt('eksik', id, sebep); if (ok) refresh(); return ok; };
  const sebepYaz = async (keys, neden) => { for (const k of keys) await saveEntry(k, { neden }); };
  const pdf = () => savePdf(eksikReport({ sess, items, entries, nameOf: u => c.names[u] || '—' }));
  return (<>
    <KontrolBaslik tur="eksik" tarih={sess.kontrol_tarihi} status={sess.status} tamam={il.tamam} toplam={il.toplam} onBack={onBack}
      onBitir={canFinish ? finish : null} bitirKapali={busy} onPdf={pdf} onIptal={boss && !closed ? cancel : null} />
    {bitir && <BitirModal tamam={il.tamam} sebepZorunlu onClose={() => setBitir(false)} onSebep={sebepYaz} onGonder={send}
      acik={il.acik.map(i => ({ key: i.key, ad: `${i.room_no} · ${i.guest}`, sebep: by[i.key]?.neden }))} />}
    {fin && !closed && (<div className="card">
      <h2 style={{ marginTop: 0 }}>Güncel rapor</h2>
      <Field label="Güncel PMS Misafir Rezervasyonları (.xlsx)" hint="Tamamlandı işaretlediğiniz kayıtların raporda gerçekten dolu olup olmadığı kontrol edilir."><input type="file" accept={XLSX} onChange={e => setFresh(e.target.files[0] || null)} /></Field>
      <div className="inline">
        <button type="button" className="btn" disabled={!fresh || busy} onClick={verify}>{busy ? 'Kontrol ediliyor…' : 'Doğrula'}</button>
        <button type="button" className="btn ghost" onClick={() => { setFin(false); setFresh(null); }}>Vazgeç</button>
      </div>
    </div>)}
    <OnayBar c={c} tur="eksik" id={sess.id} rec={sess} who={[sess.created_by, sess.submitted_by, ...entries.map(e => e.updated_by)]} onDone={refresh} />
    <Filtre show={show} onShow={setShow} q={q} onQ={setQ} label="Oda veya misafir ara" />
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
