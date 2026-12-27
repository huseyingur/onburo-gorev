'use client';
/* Check-in Kontrol (pilot): acenta voucher PDF'leri ile PMS (Elektraweb) Excel raporunu karşılaştırır.
   Dosyalar yalnızca tarayıcıda işlenir; sunucuya ham dosya gitmez, kaydedilen yalnızca sonuç satırlarıdır. */
import { useEffect, useMemo, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { readWorkbook } from '../lib/shiftplan';
import { fmtDT } from '../lib/util';
import { parsePms } from '../lib/checkin/pms';
import { readPdfText } from '../lib/checkin/read';
import { createOcr } from '../lib/checkin/ocr';
import { parseVoucher } from '../lib/checkin/vouchers';
import { runCheck, summarize } from '../lib/checkin/compare';
import { voucherReport } from '../lib/checkin/report';
import { DURUM, sira } from '../lib/onay';
import { savePdf } from './pdfsave';
import { OnayBar } from './onaybar';
import { key } from '../lib/checkin/text';
import { defaultSettings, DEFAULT_RETENTION_DAYS } from '../lib/checkin/defaults';
import { OnayBekleyenler } from './checkin-onay';
import { RoomMap, UnknownRooms } from './checkin-map';
import { codeKey } from '../lib/checkin/rooms';
import { KayitScreen } from './kayit';
import { EksikScreen } from './eksik';
import { useHashRest } from './shell';
import { guardLeave } from '../lib/navguard';
import { ask, toast, errText, Field, Msg, Segmented, SearchBox, Loading, Empty } from './ui';

const XLSX = '.xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const ICON = { err: '❌', warn: '⚠️', ok: '✅' };
const STATUS = { err: 'Uyuşmayan', warn: 'Kontrol et', ok: 'Uyuşan' }; // durum yalnız simgeyle anlatılmaz
const CLS = { err: 'is-late', warn: 'is-info', ok: 'is-ok' };
const TRACK = [['', '—'], ['bildirildi', 'Bildirildi'], ['duzeltildi', 'Düzeltildi'], ['onaylandi', 'Onaylandı']];
const BAD = { err: { background: 'var(--late-bg)', color: 'var(--late)' }, warn: { background: 'var(--sap-soft)', color: 'var(--sap)' } };

async function loadSettings() {
  const d = defaultSettings();
  const rm = await supabase.from('checkin_room_map').select('acente,voucher_key,label,pms_codes').order('acente').order('label');
  const [cm, ra, st] = await Promise.all([
    supabase.from('concept_map').select('voucher_key,pms_code,sort_order').order('sort_order').order('voucher_key'),
    supabase.from('room_alias').select('voucher_key,pms_key').order('voucher_key'),
    supabase.from('checkin_settings').select('key,value')
  ]);
  if (cm.error || ra.error || st.error || rm.error) return { roomMap: [], ...d, retentionDays: DEFAULT_RETENTION_DAYS, twoPerson: true, fallback: true };
  const kv = Object.fromEntries(st.data.map(x => [x.key, x.value]));
  return {
    concepts: cm.data.length ? cm.data : d.concepts, aliases: ra.data, roomMap: rm.data,
    excludedAgencies: Array.isArray(kv.excluded_agencies) ? kv.excluded_agencies : d.excludedAgencies,
    retentionDays: Number(kv.retention_days) || DEFAULT_RETENTION_DAYS, twoPerson: kv.istisna_iki_kisi !== false
  };
}

// Kontrol tarihi: PMS'te en çok görülen geliş tarihi
const modeDate = pms => { const n = {}; pms.forEach(r => { if (r.arrival) n[r.arrival] = (n[r.arrival] || 0) + 1; }); return Object.keys(n).sort((a, b) => n[b] - n[a])[0] || null; };

const LEAVE = { title: 'Kaydedilmemiş kontrol sonucu var', body: 'Ayrılırsanız karşılaştırma sonucu ve takip notları silinir.', confirm: 'Kaydetmeden ayrıl', cancel: 'Sonuca dön', danger: true };

function VoucherScreen({ c, openId, onUnsaved }) {
  const [tab, setTab] = useState(openId ? 'reports' : 'check');
  const [settings, setSettings] = useState(null);
  const [res, setRes] = useState(null);
  const reloadSettings = () => loadSettings().then(setSettings);
  useEffect(() => { reloadSettings(); }, []);
  // Kaydedilmemiş karşılaştırma sonucu: sayfadan ayrılma ve yenileme sorulur
  const unsaved = !!res && !res.reportId;
  useEffect(() => { onUnsaved?.(unsaved); return () => onUnsaved?.(false); }, [unsaved]); // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => (unsaved ? guardLeave(window, () => true, () => ask(LEAVE)) : undefined), [unsaved]);
  return (<>
    <div className="toolbar"><Segmented label="Bölüm" value={tab} onChange={setTab} options={[['check', 'Kontrol'], ['reports', 'Kayıtlı raporlar'], ['settings', 'Ayarlar']]} /></div>
    {!settings ? <Loading /> : (<>
      {settings.fallback && <div className="notice is-warn" role="alert">Ayar tabloları okunamadı (v57 çalıştırıldı mı?). Varsayılan ayarlar kullanılıyor.</div>}
      {tab === 'check' && <CheckTab c={c} settings={settings} res={res} setRes={setRes} />}
      {tab === 'check' && res && <UnknownRooms rows={res.rows} map={settings.roomMap} edit={!!c.isMgr} reload={reloadSettings} />}
      {tab === 'reports' && <ReportsTab c={c} openId={openId} onOpen={r => { setRes(r); setTab('check'); }} />}
      {tab === 'settings' && <SettingsTab c={c} settings={settings} reload={reloadSettings} />}
    </>)}
  </>);
}

function CheckTab({ c, settings, res, setRes }) {
  const [xl, setXl] = useState(null); const [pdfs, setPdfs] = useState([]);
  const [busy, setBusy] = useState(''); const [err, setErr] = useState('');
  const [fileKey, setFileKey] = useState(0);

  const run = async () => {
    setBusy('Dosyalar okunuyor…'); setErr('');
    try {
      const { rows: pms } = parsePms(await readWorkbook(await xl.arrayBuffer()));
      const vouchers = [], ocr = createOcr();
      try {
        for (const [i, f] of pdfs.entries()) {
          setBusy(`PDF okunuyor ${i + 1}/${pdfs.length}… (taranmış formlar OCR ile okunur, biraz sürebilir)`);
          try { vouchers.push({ name: f.name, text: await readPdfText(f, ocr) }); } catch (e) { vouchers.push({ name: f.name, error: e.message || String(e) }); }
        }
      } finally { await ocr.close(); }
      const out = runCheck({ pms, vouchers, settings, parse: t => parseVoucher(t, settings.concepts) });
      setRes({ ...out, date: modeDate(pms), track: {}, saved: null, meta: { status: 'taslak', created_by: c.me.id } });
    } catch (e) { setErr(e.message || errText(e)); } finally { setBusy(''); }
  };

  return (<>
    <div className="card">
      <Field label="PMS Excel raporu (.xlsx)" hint="Sütunlar adına göre okunur; ilk sayfa kullanılır.">
        <input key={'x' + fileKey} type="file" accept={XLSX} onChange={e => setXl(e.target.files[0] || null)} disabled={!!busy} />
      </Field>
      <Field label="Voucher PDF'leri (çoklu seçim)" hint="Cyprus Royal, MTS Tur, TourPlus, Peninsula, CB Travel. Dosyalar sunucuya yüklenmez.">
        <input key={'p' + fileKey} type="file" accept="application/pdf,.pdf" multiple onChange={e => setPdfs([...e.target.files])} disabled={!!busy} />
      </Field>
      <Msg>{err}</Msg>
      <div className="inline">
        <button type="button" className="btn" disabled={!xl || !pdfs.length || !!busy} onClick={run}>{busy || 'Karşılaştır'}</button>
        {res && <button type="button" className="btn ghost" disabled={!!busy} onClick={() => { setRes(null); setXl(null); setPdfs([]); setFileKey(k => k + 1); }}>Temizle</button>}
      </div>
    </div>
    {res && <Results c={c} res={res} setRes={setRes} />}
  </>);
}

function Results({ c, res, setRes }) {
  const [all, setAll] = useState(false); const [q, setQ] = useState(''); const [f, setF] = useState('all');
  const [open, setOpen] = useState(null); const [pm, setPm] = useState('issues'); const [saving, setSaving] = useState(false);
  const s = res.summary;
  const meta = res.meta; const locked = meta.status === 'onaylandi';
  const canSend = (meta.status === 'taslak' || meta.status === 'geri') && c.can('checkin', 'add') && (c.isMgr || meta.created_by === c.me.id);
  const match = x => !q.trim() || [x.room_no, x.guests, x.voucher_no].some(v => String(v).toLowerCase().includes(q.trim().toLowerCase()));
  const shown = useMemo(() => res.rows.filter(r => r.kind === 'match' && (all || r.status !== 'ok') && (f === 'all' || r.status === f) && match(r))
    .sort((a, b) => ['err', 'warn', 'ok'].indexOf(a.status) - ['err', 'warn', 'ok'].indexOf(b.status)), [res, all, q, f]); // eslint-disable-line react-hooks/exhaustive-deps
  const unm = res.rows.filter(r => r.kind === 'unmatched' && (all || r.status !== 'ok') && match(r));
  const noPms = res.rows.filter(r => r.notInPms && match(r)); // voucher var, PMS'te yok
  const tr = r => res.track[r.id] || {};
  const setTrack = (r, patch) => {
    const next = { ...tr(r), ...patch };
    setRes({ ...res, track: { ...res.track, [r.id]: next } });
    return next;
  };
  const persist = async (r, next) => {
    const dbId = res.saved?.[r.id];
    if (!dbId) return;
    const { data, error } = await supabase.from('checkin_report_rows').update({ takip_durumu: next.s || null, note: next.note || '' }).eq('id', dbId).select('id');
    if (error || !data?.length) toast(error ? errText(error) : 'Takip bilgisi kaydedilemedi (yetki).', { error: true });
  };
  const withTrack = rows => rows.map(r => ({ ...r, track: tr(r).s, note: tr(r).note }));

  const insertReport = async () => {
      const { data: rep, error } = await supabase.from('checkin_reports').insert({ created_by: c.me.id, kontrol_tarihi: res.date, ozet: s }).select('id').single();
      if (error) throw error;
      const payload = res.rows.map((r, i) => ({
        report_id: rep.id, sira: i, durum: r.status, kind: r.kind, oda_no: r.room_no || '', acenta: r.agency || '', voucher_no: r.voucher_no || '', misafirler: r.guests || '',
        farklar: r.diffs, detay: { fields: r.fields, nameRows: r.nameRows, template: r.template || null, ...(r.notInPms && { notInPms: true, giris: r.giris, cikis: r.cikis, oda: r.oda }) }, takip_durumu: tr(r).s || null, note: tr(r).note || ''
      }));
      const saved = {};
      for (let i = 0; i < payload.length; i += 200) {
        const { data, error: e } = await supabase.from('checkin_report_rows').insert(payload.slice(i, i + 200)).select('id,sira');
        if (e || data.length !== Math.min(200, payload.length - i)) { await supabase.from('checkin_reports').delete().eq('id', rep.id); throw e || new Error('Satırlar kaydedilemedi (yetki).'); }
        data.forEach(x => { saved[x.sira] = x.id; });
      }
      return { id: rep.id, saved };
  };
  const refreshMeta = async (id, saved) => {
    const { data, error } = await supabase.from('checkin_reports').select('*').eq('id', id).single();
    if (error) { toast(errText(error), { error: true }); return; }
    setRes({ ...res, saved, reportId: id, meta: data });
  };
  const send = async () => {
    setSaving(true);
    try {
      let { reportId: id, saved } = res;
      if (!id) { ({ id, saved } = await insertReport()); setRes({ ...res, saved, reportId: id }); }
      const { error } = await supabase.rpc('onaya_gonder', { p_tur: 'voucher', p_id: id });
      if (error) throw error;
      toast('Rapor kaydedildi ve onaya gönderildi.');
      await refreshMeta(id, saved);
    } catch (e) { toast(errText(e), { error: true }); } finally { setSaving(false); }
  };

  const pdf = () => {
    const stamp = (u, at) => `${c.names[u] || '—'}${at ? ` (${fmtDT(at)})` : ''}`;
    savePdf(voucherReport({ date: res.date, now: fmtDT(new Date().toISOString()), summary: s, rows: withTrack(res.rows), mode: pm, status: meta.status,
      who: stamp(meta.created_by, meta.created_at), approver: locked ? stamp(meta.decided_by, meta.decided_at) : '', note: meta.durum_notu }));
  };

  return (<>
    <div className="notice">{res.date ? `Kontrol tarihi: ${res.date.split('-').reverse().join('.')} · ` : ''}Sistem şüpheli durumu işaretler; son karar sizindir.</div>
    <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fit,minmax(150px,1fr))", gap: "var(--s3)" }}>
      {[['Uyuşan', s.ok, 'ok'], ['Kontrol et', s.warn, 'warn'], ['Uyuşmayan', s.err, 'err']].map(([l, n, k]) => <div key={k} className="card"><span className={`badge ${CLS[k]}`}>{ICON[k]} {l}</span><h2 style={{ margin: '6px 0 0' }}>{n}</h2></div>)}
      <div className="card"><span className="badge">Toplam kayıt</span><h2 style={{ margin: '6px 0 0' }}>{s.total}</h2></div>
    </div>
    <div className="toolbar">
      <SearchBox value={q} onChange={setQ} label="Oda no, isim, voucher no ara" />
      <Segmented label="Durum" value={f} onChange={setF} options={[['all', 'Hepsi'], ...['err', 'warn', 'ok'].map(k => [k, `${ICON[k]} ${STATUS[k]}`])]} />
      <label className="inline"><input type="checkbox" checked={all} onChange={e => setAll(e.target.checked)} /> Tümünü göster</label>
      <Segmented label="Rapor kapsamı" value={pm} onChange={setPm} options={[['issues', 'Sadece uyuşmazlıklar'], ['all', 'Tümü']]} />
      {canSend && <button type="button" className="btn" disabled={saving} onClick={send}>{saving ? 'Gönderiliyor…' : res.reportId ? 'Onaya gönder' : 'Kaydet ve onaya gönder'}</button>}
      <button type="button" className="btn ghost" onClick={pdf}>PDF indir</button>
    </div>
    {res.reportId && <p className="meta">{DURUM[meta.status]}. {locked ? 'Rapor kilitli.' : 'Takip durumu ve notlar anında kaydedilir.'} Ham dosyalar saklanmaz.</p>}
    {res.reportId && <OnayBar c={c} tur="voucher" id={res.reportId} rec={meta} who={[meta.created_by, meta.submitted_by]} onDone={() => refreshMeta(res.reportId, res.saved)} />}

    <h2>Karşılaştırma</h2>
    {!shown.length ? <Empty title={all ? 'Kayıt yok' : 'Uyuşmazlık yok'}>{all ? 'Filtreye uyan satır bulunamadı.' : 'Tüm eşleşen kayıtlar uyumlu. "Tümünü göster" ile hepsini görebilirsiniz.'}</Empty> : (
      <table className="rtable"><thead><tr><th>Durum</th><th>Oda No</th><th>Acenta</th><th>Voucher No</th><th>Misafirler</th><th>Farklar</th><th>Takip</th></tr></thead><tbody>
        {shown.map(r => (<RowView key={r.id} locked={locked} r={r} open={open === r.id} toggle={() => setOpen(open === r.id ? null : r.id)} t={tr(r)} onTrack={p => setTrack(r, p)} persist={n => persist(r, n)} />))}
      </tbody></table>)}

    {noPms.length > 0 && (<>
      <h2>PMS'te olmayan voucherlar ({noPms.length})</h2>
      <p className="meta">Voucher'ı gelen ama PMS giriş listesinde karşılığı bulunamayan odalar. Acente, voucher formatındaki acentedir.</p>
      <table className="rtable"><thead><tr><th>Acente</th><th>Misafirler</th><th>Voucher No</th><th>Giriş – Çıkış</th><th>Oda tipi</th></tr></thead><tbody>
        {noPms.map(r => (<tr key={r.id}><td data-label="Acente">{r.template || r.agency || '—'}</td><td data-label="Misafirler">{r.guests || '—'}</td><td data-label="Voucher No">{r.voucher_no}</td>
          <td data-label="Giriş – Çıkış">{[r.giris, r.cikis].map(d => (d ? d.split('-').reverse().join('.') : '—')).join(' – ')}</td><td data-label="Oda tipi">{r.oda || '—'}</td></tr>))}
      </tbody></table>
    </>)}

    <h2>Eşleşmeyenler</h2>
    <p className="meta">PMS'te bulunamayan voucherlar ve voucher'ı yüklenmeyen PMS satırları.</p>
    {!unm.length ? <p className="meta">Eşleşmeyen kayıt yok.</p> : (
      <table className="rtable"><thead><tr><th>Durum</th><th>Oda No</th><th>Acenta</th><th>Voucher No / Dosya</th><th>Misafirler</th><th>Açıklama</th><th>Takip</th></tr></thead><tbody>
        {unm.map(r => (<tr key={r.id}><td data-label="Durum">{ICON[r.status]} {STATUS[r.status]}</td><td data-label="Oda No">{r.room_no}</td><td data-label="Acenta">{r.agency || r.template || '—'}</td><td data-label="Voucher">{r.voucher_no}</td><td data-label="Misafirler">{r.guests}</td><td data-label="Açıklama">{r.diffs.map(d => d.text).join(' | ')}{r.text && <details><summary>Voucher metni (sorun giderme)</summary><pre style={{ whiteSpace: 'pre-wrap', fontSize: '.85em' }}>{r.text}</pre></details>}</td><td className="act"><Track t={tr(r)} locked={locked} onTrack={p => setTrack(r, p)} persist={n => persist(r, n)} /></td></tr>))}
      </tbody></table>)}
  </>);
}

function Track({ t, locked, onTrack, persist }) {
  return (<span className="inline">
    <select aria-label="Takip durumu" disabled={locked} value={t.s || ''} onChange={e => persist(onTrack({ s: e.target.value }))}>{TRACK.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
    <input type="text" aria-label="Not" disabled={locked} placeholder="Not" maxLength={300} value={t.note || ''} onChange={e => onTrack({ note: e.target.value })} onBlur={() => persist(t)} />
  </span>);
}

function RowView({ r, open, toggle, t, locked, onTrack, persist }) {
  return (<>
    <tr onClick={toggle} style={{ cursor: 'pointer' }}>
      <td data-label="Durum">{ICON[r.status]} {STATUS[r.status]}</td><td data-label="Oda No">{r.room_no}</td><td data-label="Acenta">{r.agency}</td><td data-label="Voucher No">{r.voucher_no}</td>
      <td data-label="Misafirler">{r.guests}</td><td data-label="Farklar">{r.diffs.map(d => d.text).join(' | ') || 'Uyumlu'}</td>
      <td className="act" onClick={e => e.stopPropagation()}>
        <button type="button" className="btn quiet sm" aria-expanded={open} aria-label={`Oda ${r.room_no || '—'} ayrıntısı`} onClick={toggle}>{open ? 'Gizle' : 'Detay'}</button>
        {r.status !== 'ok' && <Track t={t} locked={locked} onTrack={onTrack} persist={persist} />}
      </td>
    </tr>
    {open && <tr><td colSpan={7}><Detail r={r} /></td></tr>}
  </>);
}

function Detail({ r }) {
  const cell = lv => (lv ? BAD[lv] : undefined);
  return (<div className="card">
    {r.template && <p className="meta">Şablon: {r.template}</p>}
    {r.fields.length > 0 && <table><thead><tr><th>Alan</th><th>Voucher</th><th>PMS</th></tr></thead><tbody>
      {r.fields.map((x, i) => <tr key={i}><td>{x.label}</td><td style={cell(x.level)}>{String(x.voucher)}</td><td style={cell(x.level)}>{String(x.pms)}</td></tr>)}
    </tbody></table>}
    {r.nameRows.length > 0 && <table style={{ marginTop: 8 }}><thead><tr><th>İsim (voucher)</th><th>İsim (PMS)</th></tr></thead><tbody>
      {r.nameRows.map((x, i) => <tr key={i}><td style={cell(x.level)}>{x.voucher}</td><td style={cell(x.level)}>{x.pms}</td></tr>)}
    </tbody></table>}
    {r.text && <details style={{ marginTop: 8 }}><summary>Voucher metni (sorun giderme)</summary><pre style={{ whiteSpace: 'pre-wrap', fontSize: '.85em' }}>{r.text}</pre></details>}
    {!r.fields.length && r.diffs.map((d, i) => <p key={i} className="meta">{d.text}</p>)}
  </div>);
}

function ReportsTab({ c, onOpen, openId }) {
  const [list, setList] = useState(null); const [err, setErr] = useState('');
  const load = () => supabase.from('checkin_reports').select('*').neq('status', 'iptal').order('created_at', { ascending: false }).limit(100)
    .then(({ data, error }) => { if (error) setErr(errText(error)); else setList(data); });
  useEffect(() => { load(); }, []);
  const open = async rep => {
    const { data, error } = await supabase.from('checkin_report_rows').select('*').eq('report_id', rep.id).order('sira');
    if (error) { toast(errText(error), { error: true }); return; }
    const saved = {}, track = {};
    const rows = data.map(x => { saved[x.sira] = x.id; if (x.takip_durumu || x.note) track[x.sira] = { s: x.takip_durumu || '', note: x.note || '' };
      return { id: x.sira, kind: x.kind, status: x.durum, room_no: x.oda_no, agency: x.acenta, voucher_no: x.voucher_no, guests: x.misafirler, diffs: x.farklar || [], fields: x.detay?.fields || [], nameRows: x.detay?.nameRows || [], template: x.detay?.template, notInPms: x.detay?.notInPms, giris: x.detay?.giris, cikis: x.detay?.cikis, oda: x.detay?.oda }; });
    onOpen({ rows, summary: summarize(rows), date: rep.kontrol_tarihi, track, saved, reportId: rep.id, meta: rep });
  };
  const [why, setWhy] = useState(null); // iptal sebebi kutusu: { id, text }
  const cancel = async () => {
    const { error } = await supabase.rpc('kontrol_iptal', { p_tur: 'voucher', p_id: why.id, p_not: why.text.trim() });
    if (error) { toast(errText(error), { error: true }); return; }
    toast('Rapor iptal edildi.'); setWhy(null); load();
  };
  useEffect(() => { const r = openId && list?.find(x => x.id === openId); if (r) open(r); }, [list]); // eslint-disable-line react-hooks/exhaustive-deps
  if (err) return <Msg>{err}</Msg>;
  if (!list) return <Loading />;
  if (!list.length) return <Empty title="Kayıtlı rapor yok">Karşılaştırma sonrası "Kaydet ve onaya gönder" ile saklayabilirsiniz.</Empty>;
  return (<>{why && (<div className="card inline">
      <input autoFocus aria-label="İptal sebebi" placeholder="İptal sebebi (zorunlu)" maxLength={300} value={why.text} onChange={e => setWhy({ ...why, text: e.target.value })} style={{ minWidth: 240 }} />
      <button type="button" className="btn" disabled={!why.text.trim()} onClick={cancel}>İptali onayla</button>
      <button type="button" className="btn ghost" onClick={() => setWhy(null)}>Vazgeç</button>
    </div>)}
    <table className="rtable"><thead><tr><th>Kontrol tarihi</th><th>Hazırlayan</th><th>Oluşturulma</th><th>Durum</th><th>Uyuşan</th><th>Kontrol</th><th>Hata</th><th /></tr></thead><tbody>
    {list.map(r => (<tr key={r.id}><td data-label="Kontrol tarihi">{r.kontrol_tarihi ? r.kontrol_tarihi.split('-').reverse().join('.') : '—'}</td><td data-label="Hazırlayan">{c.names[r.created_by] || '—'}</td><td data-label="Oluşturulma">{fmtDT(r.created_at)}</td><td data-label="Durum">{DURUM[r.status]}</td>
      <td data-label="Uyuşan">{r.ozet?.ok}</td><td data-label="Kontrol">{r.ozet?.warn}</td><td data-label="Hata">{r.ozet?.err}</td>
      <td className="act"><button type="button" className="btn sm" onClick={() => open(r)}>Aç</button> {c.isMgr && ['taslak', 'acik', 'geri'].includes(r.status) && <button type="button" className="btn ghost sm" onClick={() => setWhy({ id: r.id, text: '' })}>İptal et</button>}</td></tr>))}
  </tbody></table></>);
}

/* Ayarlar: konsept eşleme (sıra önemli) ve oda tipi alias tabloları Supabase'te; yalnızca yönetici / süpervizör düzenler */
function SettingsTab({ c, settings, reload }) {
  const edit = !!c.isMgr; // ayarları yalnızca yönetici / süpervizör değiştirir (RLS de aynısını zorlar)
  const [cm, setCm] = useState(settings.concepts.map(x => ({ ...x })));
  const [ex, setEx] = useState(settings.excludedAgencies.join(', '));
  const [days, setDays] = useState(String(settings.retentionDays));
  const [two, setTwo] = useState(settings.twoPerson);
  const [busy, setBusy] = useState(false);

  async function sync(table, col, rows) { // upsert + silinenleri kaldır; RLS 0 satır döndürürse hata say
    const { data: old, error: e0 } = await supabase.from(table).select(col);
    if (e0) throw e0;
    if (rows.length) { const { data, error } = await supabase.from(table).upsert(rows, { onConflict: col }).select(col); if (error || data.length !== rows.length) throw error || new Error('Kaydedilemedi (yetki).'); }
    const gone = old.map(x => x[col]).filter(k => !rows.some(r => r[col] === k));
    if (gone.length) { const { error } = await supabase.from(table).delete().in(col, gone).select(col); if (error) throw error; }
  }
  const save = async () => {
    setBusy(true);
    try {
      const concepts = cm.filter(x => key(x.voucher_key) && key(x.pms_code)).map((x, i) => ({ voucher_key: key(x.voucher_key), pms_code: codeKey(x.pms_code), sort_order: (i + 1) * 10 }));
      const n = Math.max(1, Math.trunc(Number(days) || DEFAULT_RETENTION_DAYS));
      await sync('concept_map', 'voucher_key', concepts);
      const { data, error } = await supabase.from('checkin_settings').upsert([
        { key: 'excluded_agencies', value: ex.split(',').map(x => x.trim()).filter(Boolean) }, { key: 'retention_days', value: n }, { key: 'istisna_iki_kisi', value: two }
      ], { onConflict: 'key' }).select('key');
      if (error || data.length !== 3) throw error || new Error('Kaydedilemedi (yetki).');
      toast('Ayarlar kaydedildi.'); await reload();
    } catch (e) { toast(errText(e), { error: true }); } finally { setBusy(false); }
  };
  const list = (rows, set, a, b, la, lb) => (<>
    {rows.map((x, i) => (<div className="inline" key={i}>
      <input aria-label={la} placeholder={la} value={x[a]} disabled={!edit} onChange={e => set(rows.map((y, j) => (j === i ? { ...y, [a]: e.target.value } : y)))} />
      <input aria-label={lb} placeholder={lb} value={x[b]} disabled={!edit} onChange={e => set(rows.map((y, j) => (j === i ? { ...y, [b]: e.target.value } : y)))} />
      {edit && <button type="button" className="btn ghost sm" onClick={() => set(rows.filter((_, j) => j !== i))}>Sil</button>}
    </div>))}
    {edit && <button type="button" className="btn ghost sm" onClick={() => set([...rows, { [a]: '', [b]: '' }])}>Satır ekle</button>}
  </>);
  return (<><RoomMap rows={settings.roomMap} edit={edit} reload={reload} /><div className="card">
    {!edit && <p className="meta">Ayarları yalnızca yönetici veya süpervizör değiştirebilir.</p>}
    <h2>Konsept eşleme</h2>
    <p className="meta">Voucher metninde aranan ifade (boşluksuz, büyük harf) → PMS "Pan Tipi" kodu. Sıra önemlidir: ilk eşleşen kazanır (ULTRAALLINCLUSIVE, ALLINCLUSIVE'den önce olmalı).</p>
    {list(cm, setCm, 'voucher_key', 'pms_code', 'Voucher ifadesi', 'PMS kodu')}
    <h2>Diğer</h2>
    <Field label="Voucher beklenmeyen acentalar" hint="Virgülle ayırın. Bu acentaların voucher'ı yüklenmediyse uyarı çıkmaz."><input value={ex} disabled={!edit} onChange={e => setEx(e.target.value)} /></Field>
    <Field label="Rapor saklama süresi (gün)" hint="Süresi dolan kayıtlar otomatik silinir. Onaylanan ve onay bekleyen raporlar 1 yıl saklanır."><input type="number" min="1" value={days} disabled={!edit} onChange={e => setDays(e.target.value)} /></Field>
    <label className="inline"><input type="checkbox" checked={two} disabled={!edit} onChange={e => setTwo(e.target.checked)} /> Kayıt belgesi istisnasını, kaydı açan kişiden farklı bir kullanıcı kapatsın</label>
    {edit && <button type="button" className="btn" disabled={busy} onClick={save}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button>}
  </div></>);
}

/* Sayfa kabuğu: iki kontrol türü */
export function CheckinPage({ c, pendingCount = 0 }) {
  const [mode, setMode] = useState('kayit');
  const [target, setTarget] = useState(null); // onay listesinden açılan kayıt
  const unsaved = useRef(false);
  const go = async (m, id = null) => {
    if (unsaved.current && m !== mode && !(await ask(LEAVE))) return;
    setTarget(id ? { mode: m, id } : null); setMode(m);
  };
  const rest = useHashRest(); // Vardiyayı Kapat kartından gelen #checkin/<kayit|voucher|eksik>/<id>
  useEffect(() => { const [m, id] = rest.split('/'); if (id && ['kayit', 'voucher', 'eksik'].includes(m)) go(m, id); }, [rest]); // eslint-disable-line react-hooks/exhaustive-deps
  const opts = [['kayit', 'Kayıt belgesi kontrolü'], ['voucher', 'Voucher kontrolü'], ['eksik', 'Eksik bilgi kontrolü'], ...(sira(c.me) >= 2 ? [['onay', pendingCount ? `Onay bekleyenler (${pendingCount})` : 'Onay bekleyenler']] : [])];
  return (<>
    <div className="toolbar"><Segmented label="Bölüm" value={mode} onChange={m => go(m)} options={opts} /></div>
    {mode === 'kayit' && <KayitScreen key={target?.id} c={c} initialId={target?.id} />}
    {mode === 'voucher' && <VoucherScreen key={target?.id} c={c} openId={target?.id} onUnsaved={v => { unsaved.current = v; }} />}
    {mode === 'eksik' && <EksikScreen key={target?.id} c={c} initialId={target?.id} />}
    {mode === 'onay' && <OnayBekleyenler c={c} onOpen={go} />}
  </>);
}
