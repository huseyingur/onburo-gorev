'use client';
/* Check-in Kontrol (pilot): acenta voucher PDF'leri ile PMS (Elektraweb) Excel raporunu karşılaştırır.
   Dosyalar yalnızca tarayıcıda işlenir; sunucuya ham dosya gitmez, kaydedilen yalnızca sonuç satırlarıdır. */
import { useEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { readWorkbook } from '../lib/shiftplan';
import { fmtDT } from '../lib/util';
import { fetchAll } from './data';
import { parsePms } from '../lib/checkin/pms';
import { readPdfText } from '../lib/checkin/read';
import { createOcr } from '../lib/checkin/ocr';
import { parseVoucher } from '../lib/checkin/vouchers';
import { runCheck, summarize } from '../lib/checkin/compare';
import { voucherReport } from '../lib/checkin/report';
import { voucherAcik, voucherIlerleme } from '../lib/kontrol/durum';
import { vardiyaListesi } from '../lib/kontrol/vardiya';
import { tasiTakip, takipKolonlari } from '../lib/kontrol/yenile';
import { savePdf } from './pdfsave';
import { OnayBar } from './onaybar';
import { OnayBekleyenler } from './checkin-onay';
import { UnknownRooms } from './checkin-map';
import { loadSettings, KontrolAyar } from './kontrol-ayar';
import { KontrolGiris } from './kontrol-giris';
import { KontrolBaslik, KontrolGecmisi, BitirModal, Filtre, AyniTarih, ayniTarihKaydi, VardiyaSec, TUR_ADI, iptalEt } from './kontrol-ortak';
import { KayitScreen } from './kayit';
import { EksikScreen } from './eksik';
import { useHashRest } from './shell';
import { toast, errText, Field, Msg, Segmented, Loading, Empty } from './ui';

const XLSX = '.xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
const ICON = { err: '❌', warn: '⚠️', ok: '✅' };
const STATUS = { err: 'Uyuşmayan', warn: 'Kontrol et', ok: 'Uyuşan' }; // durum yalnız simgeyle anlatılmaz
const CLS = { err: 'is-late', warn: 'is-info', ok: 'is-ok' };
const TRACK = [['', '—'], ['bildirildi', 'Bildirildi'], ['duzeltildi', 'Düzeltildi'], ['onaylandi', 'Sorun yok']];
const BAD = { err: { background: 'var(--late-bg)', color: 'var(--late)' }, warn: { background: 'var(--sap-soft)', color: 'var(--sap)' } };

// Kontrol tarihi: PMS'te en çok görülen geliş tarihi
const modeDate = pms => { const n = {}; pms.forEach(r => { if (r.arrival) n[r.arrival] = (n[r.arrival] || 0) + 1; }); return Object.keys(n).sort((a, b) => n[b] - n[a])[0] || null; };

const DUZENLENIR = ['acik', 'geri'];

// Sonuç satırı -> veritabanı satırı (sira = ekrandaki satır kimliği)
const satir = (r, i, t = {}) => ({
  sira: i, durum: r.status, kind: r.kind, oda_no: r.room_no || '', acenta: r.agency || '', voucher_no: r.voucher_no || '', misafirler: r.guests || '',
  farklar: r.diffs, detay: { fields: r.fields, nameRows: r.nameRows, template: r.template || null, ...(r.notInPms && { notInPms: true, giris: r.giris, cikis: r.cikis, oda: r.oda }) }, takip_durumu: t.s || null, note: t.note || ''
});

function VoucherScreen({ c, openId, istenen, onBack }) {
  const [settings, setSettings] = useState(null);
  const [res, setRes] = useState(null); const [loading, setLoading] = useState(!!openId);
  const reloadSettings = () => loadSettings().then(setSettings);
  const open = async id => {
    const [rep, rows] = await Promise.all([
      supabase.from('checkin_reports').select('*').eq('id', id).single(),
      fetchAll(() => supabase.from('checkin_report_rows').select('*').eq('report_id', id).order('sira'))
    ]);
    setLoading(false);
    if (rep.error || rows.error) { toast(errText(rep.error || rows.error), { error: true }); return; }
    setRes(fromDb(rep.data, rows.data));
  };
  useEffect(() => { reloadSettings(); if (openId) Promise.resolve().then(() => open(openId)); }, []); // eslint-disable-line react-hooks/exhaustive-deps
  if (!settings || loading) return <Loading />;
  return (<>
    {settings.fallback && <div className="notice is-warn" role="alert">Ayar tabloları okunamadı (v57 çalıştırıldı mı?). Varsayılan ayarlar kullanılıyor.</div>}
    {!res && <div className="toolbar"><button type="button" className="btn ghost sm" onClick={onBack}>← Kontroller</button><strong>{TUR_ADI.voucher}</strong></div>}
    <CheckTab c={c} settings={settings} res={res} setRes={setRes} open={open} istenen={istenen} onBack={onBack} />
    {res && <UnknownRooms rows={res.rows} map={settings.roomMap} edit={!!c.isMgr} reload={reloadSettings} />}
    {!res && <KontrolGecmisi tur="voucher" c={c} onOpen={id => { setLoading(true); open(id); }} />}
  </>);
}

// Veritabanı satırları -> ekrandaki karşılaştırma sonucu
function fromDb(rep, data) {
  const saved = {}, track = {};
  const rows = data.map(x => { saved[x.sira] = x.id; if (x.takip_durumu || x.note) track[x.sira] = { s: x.takip_durumu || '', note: x.note || '' };
    return { id: x.sira, kind: x.kind, status: x.durum, room_no: x.oda_no, agency: x.acenta, voucher_no: x.voucher_no, guests: x.misafirler, diffs: x.farklar || [], fields: x.detay?.fields || [], nameRows: x.detay?.nameRows || [], template: x.detay?.template, notInPms: x.detay?.notInPms, giris: x.detay?.giris, cikis: x.detay?.cikis, oda: x.detay?.oda }; });
  return { rows, summary: summarize(rows), date: rep.kontrol_tarihi, track, saved, reportId: rep.id, meta: rep };
}

function CheckTab({ c, settings, res, setRes, open, istenen, onBack }) {
  const [xl, setXl] = useState(null); const [pdfs, setPdfs] = useState([]);
  const [busy, setBusy] = useState(''); const [err, setErr] = useState('');
  const [sor, setSor] = useState(null); // aynı tarihte açık kontrol sorusu
  const [v, setV] = useState(() => vardiyaListesi(istenen).secili);
  // dosyaları yalnız kaydın sahibi veya yönetici / süpervizör yeniden yükleyebilir (voucher_kaydet aynısını zorlar)
  const editable = !res || (DUZENLENIR.includes(res.meta.status) && (c.isMgr || res.meta.created_by === c.me.id));

  const kaydet = async (out, date) => {
    setBusy('Kaydediliyor…');
    const yenile = res && DUZENLENIR.includes(res.meta.status); // aynı kaydın dosyaları yeniden yüklenir
    let track = {};
    if (yenile) { // dosyalar okunurken yazılan notlar ekrandaki eski kopyada yoktur: veritabanındaki son hali taşınır
      const eski = await fetchAll(() => supabase.from('checkin_report_rows').select('*').eq('report_id', res.reportId).order('sira'));
      if (eski.error) throw eski.error;
      const son = fromDb(res.meta, eski.data);
      track = tasiTakip(son.rows, son.track, out.rows);
    }
    const { data: id, error } = await supabase.rpc('voucher_kaydet', { p_id: yenile ? res.reportId : null, p_tarih: date, p_ozet: out.summary, p_rows: out.rows.map((r, i) => satir(r, i, track[r.id])), p_gun: v.gun, p_vardiya: v.vardiya });
    if (error) throw error;
    const [meta, ids] = await Promise.all([
      supabase.from('checkin_reports').select('*').eq('id', id).single(),
      supabase.from('checkin_report_rows').select('id,sira').eq('report_id', id)
    ]);
    if (meta.error || ids.error) throw meta.error || ids.error;
    setRes({ ...out, date, track, saved: Object.fromEntries(ids.data.map(x => [x.sira, x.id])), reportId: id, meta: meta.data });
  };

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
      const date = modeDate(pms);
      if (!(res && DUZENLENIR.includes(res.meta.status))) {
        const onceki = await ayniTarihKaydi('voucher', date, v);
        if (onceki) { setSor({ ...onceki, date, out }); return; }
      }
      await kaydet(out, date);
    } catch (e) { setErr(e.message || errText(e)); } finally { setBusy(''); }
  };

  return (<>
    {res && <Results c={c} res={res} setRes={setRes} reload={() => open(res.reportId)} onBack={onBack} />}
    {editable && (<>{res && <h2>Dosyalar</h2>}
    <div className="card">
      <Field label="PMS Excel raporu (.xlsx)" hint="Sütunlar adına göre okunur; ilk sayfa kullanılır.">
        <input type="file" accept={XLSX} onChange={e => setXl(e.target.files[0] || null)} disabled={!!busy} />
      </Field>
      <Field label="Voucher PDF'leri (çoklu seçim)" hint="Cyprus Royal, MTS Tur, TourPlus, Peninsula, CB Travel. Dosyalar sunucuya yüklenmez.">
        <input type="file" accept="application/pdf,.pdf" multiple onChange={e => setPdfs([...e.target.files])} disabled={!!busy} />
      </Field>
      {!res && <VardiyaSec value={v} onChange={setV} />}
      <Msg>{err}</Msg>
      <div className="inline">
        <button type="button" className="btn" disabled={!xl || !pdfs.length || !!busy} onClick={run}>{busy || (res && DUZENLENIR.includes(res.meta.status) ? 'Dosyaları yeniden yükle' : 'Karşılaştır')}</button>
      </div>
    </div></>)}
    {sor && <AyniTarih tarih={sor.date} kayit={sor.kayit} ayniVardiya={sor.ayniVardiya} ad={c.names[sor.kayit.created_by]} onClose={() => setSor(null)} onKatil={() => { setSor(null); open(sor.kayit.id); }}
      onYeni={async () => { const x = sor; setSor(null); setBusy('Kaydediliyor…'); try { await kaydet(x.out, x.date); } catch (e) { setErr(e.message || errText(e)); } finally { setBusy(''); } }} />}
  </>);
}

function Results({ c, res, setRes, reload, onBack }) {
  const [q, setQ] = useState(''); const [show, setShow] = useState('open'); const [bitir, setBitir] = useState(false);
  const [open, setOpen] = useState(null); const [pm, setPm] = useState('issues');
  const s = res.summary;
  const meta = res.meta; const locked = !DUZENLENIR.includes(meta.status);
  const canSend = !locked && c.can('checkin', 'add') && (c.isMgr || meta.created_by === c.me.id);
  const match = x => !q.trim() || [x.room_no, x.guests, x.voucher_no].some(v => String(v).toLowerCase().includes(q.trim().toLowerCase()));
  const goster = r => show === 'all' || (show === 'open') === voucherAcik(r, res.track[r.id]);
  const shown = res.rows.filter(r => r.kind === 'match' && goster(r) && match(r))
    .sort((a, b) => ['err', 'warn', 'ok'].indexOf(a.status) - ['err', 'warn', 'ok'].indexOf(b.status));
  const unm = res.rows.filter(r => r.kind === 'unmatched' && !r.notInPms && goster(r) && match(r));
  const noPms = res.rows.filter(r => r.notInPms && goster(r) && match(r)); // voucher var, PMS'te yok
  const tr = r => res.track[r.id] || {};
  const setTrack = (r, patch) => {
    const next = { ...tr(r), ...patch };
    setRes({ ...res, track: { ...res.track, [r.id]: next } });
    return next;
  };
  const persist = async (r, patch) => {
    const dbId = res.saved?.[r.id];
    if (!dbId) return;
    const { data, error } = await supabase.from('checkin_report_rows').update(takipKolonlari(patch)).eq('id', dbId).select('id');
    if (error || !data?.length) { // satır başkasının yeniden yüklemesiyle değişmiş olabilir
      toast(error ? errText(error) : 'Takip bilgisi kaydedilemedi. Liste yenilendi, tekrar deneyin.', { error: true });
      await reload();
    }
  };
  const withTrack = rows => rows.map(r => ({ ...r, track: tr(r).s, note: tr(r).note }));

  const refreshMeta = async () => {
    const { data, error } = await supabase.from('checkin_reports').select('*').eq('id', res.reportId).single();
    if (error) { toast(errText(error), { error: true }); return; }
    setRes({ ...res, meta: data });
  };
  const ilerleme = voucherIlerleme(res.rows, res.track);
  // Bitirme penceresinden birden çok satıra aynı sebep
  const sebepYaz = async (ids, note) => {
    const track = { ...res.track };
    for (const id of ids) {
      track[id] = { ...track[id], note };
      await persist({ id }, { note });
    }
    setRes({ ...res, track });
  };
  const send = async () => {
    const { error } = await supabase.rpc('onaya_gonder', { p_tur: 'voucher', p_id: res.reportId });
    if (error) { toast(errText(error), { error: true }); return; }
    toast('Rapor onaya gönderildi.'); setBitir(false);
    await refreshMeta();
  };
  const pdf = () => {
    const stamp = (u, at) => `${c.names[u] || '—'}${at ? ` (${fmtDT(at)})` : ''}`;
    savePdf(voucherReport({ date: res.date, now: fmtDT(new Date().toISOString()), summary: s, rows: withTrack(res.rows), mode: pm, status: meta.status,
      who: stamp(meta.created_by, meta.created_at), approver: meta.status === 'onaylandi' ? stamp(meta.decided_by, meta.decided_at) : '', note: meta.durum_notu }));
  };

  return (<>
    <KontrolBaslik tur="voucher" tarih={res.date} status={meta.status} tamam={ilerleme.tamam} toplam={ilerleme.toplam} onBack={onBack}
      onBitir={canSend ? async () => { await reload(); setBitir(true); } : null}
      onPdf={pdf}
      onIptal={c.isMgr && !locked ? async sebep => { const ok = await iptalEt('voucher', res.reportId, sebep); if (ok) await refreshMeta(); return ok; } : null}
      ek={<Segmented label="Rapor kapsamı" value={pm} onChange={setPm} options={[['issues', 'Sadece uyuşmazlıklar'], ['all', 'Tümü']]} />} />
    <div className="notice">Sistem şüpheli durumu işaretler; son karar sizindir.</div>
    {bitir && <BitirModal tamam={ilerleme.tamam} sebepZorunlu onClose={() => setBitir(false)} onSebep={sebepYaz} onGonder={send}
      acik={ilerleme.acik.map(r => ({ key: r.id, ad: `${r.room_no || '—'} · ${r.guests || r.voucher_no}`, sebep: res.track[r.id]?.note }))} />}
    <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fit,minmax(150px,1fr))", gap: "var(--s3)" }}>
      {[['Uyuşan', s.ok, 'ok'], ['Kontrol et', s.warn, 'warn'], ['Uyuşmayan', s.err, 'err']].map(([l, n, k]) => <div key={k} className="card"><span className={`badge ${CLS[k]}`}>{ICON[k]} {l}</span><h2 style={{ margin: '6px 0 0' }}>{n}</h2></div>)}
      <div className="card"><span className="badge">Toplam kayıt</span><h2 style={{ margin: '6px 0 0' }}>{s.total}</h2></div>
    </div>
    <Filtre show={show} onShow={setShow} q={q} onQ={setQ} label="Oda no, isim, voucher no ara" />
    <p className="meta">{locked ? 'Rapor kilitli.' : 'Takip durumu ve notlar anında kaydedilir; açık kalan satıra not zorunlu.'} Ham dosyalar saklanmaz.</p>
    <OnayBar c={c} tur="voucher" id={res.reportId} rec={meta} who={[meta.created_by, meta.submitted_by]} onDone={refreshMeta} />

    <h2>Karşılaştırma</h2>
    {!shown.length ? <Empty title={show === 'open' ? 'Açık satır yok' : 'Kayıt yok'}>{show === 'open' ? '"Tümü" ile hepsini görebilirsiniz.' : 'Filtreye uyan satır bulunamadı.'}</Empty> : (
      <table className="rtable"><thead><tr><th>Durum</th><th>Oda No</th><th>Acenta</th><th>Voucher No</th><th>Misafirler</th><th>Farklar</th><th>Takip</th></tr></thead><tbody>
        {shown.map(r => (<RowView key={r.id} locked={locked} r={r} open={open === r.id} toggle={() => setOpen(open === r.id ? null : r.id)} t={tr(r)} onTrack={p => setTrack(r, p)} persist={n => persist(r, n)} />))}
      </tbody></table>)}

    {noPms.length > 0 && (<>
      <h2>PMS'te olmayan voucherlar ({noPms.length})</h2>
      <p className="meta">Voucher'ı gelen ama PMS giriş listesinde karşılığı bulunamayan odalar. Acente, voucher formatındaki acentedir.</p>
      <table className="rtable"><thead><tr><th>Acente</th><th>Misafirler</th><th>Voucher No</th><th>Giriş – Çıkış</th><th>Oda tipi</th><th>Takip</th></tr></thead><tbody>
        {noPms.map(r => (<tr key={r.id}><td data-label="Acente">{r.template || r.agency || '—'}</td><td data-label="Misafirler">{r.guests || '—'}</td><td data-label="Voucher No">{r.voucher_no}</td>
          <td data-label="Giriş – Çıkış">{[r.giris, r.cikis].map(d => (d ? d.split('-').reverse().join('.') : '—')).join(' – ')}</td><td data-label="Oda tipi">{r.oda || '—'}</td><td className="act"><Track t={tr(r)} locked={locked} onTrack={p => setTrack(r, p)} persist={n => persist(r, n)} /></td></tr>))}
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
  const ilk = useRef(''); // yalnız gerçekten değiştirilen not yazılır
  return (<span className="inline">
    <select aria-label="Takip durumu" disabled={locked} value={t.s || ''} onChange={e => { const s = e.target.value; onTrack({ s }); persist({ s }); }}>{TRACK.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select>
    <input type="text" aria-label="Not" disabled={locked} placeholder="Not" maxLength={300} value={t.note || ''} onFocus={e => { ilk.current = e.target.value; }} onChange={e => onTrack({ note: e.target.value })} onBlur={e => { if (e.target.value !== ilk.current) persist({ note: e.target.value }); }} />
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

/* Sayfa kabuğu: giriş kartları -> kontrol ekranı */
export function CheckinPage({ c, pendingCount = 0 }) {
  const [view, setView] = useState({ mode: null, id: null, n: 0 });
  const go = (mode, id = null, istenen = null) => setView(v => ({ mode, id, istenen, n: v.n + 1 }));
  const back = () => go(null);
  const rest = useHashRest(); // Vardiyayı Kapat kartından gelen #checkin/<kayit|voucher|eksik>/<id>/<gün>/<vardiya>
  const [seen, setSeen] = useState('');
  if (seen !== rest) { // bağlantı değişince ilgili kontrol açılır
    setSeen(rest);
    const [m, id, gun, vardiya] = rest.split('/');
    if (['kayit', 'voucher', 'eksik'].includes(m)) go(m, id || null, gun ? { gun, vardiya } : null);
  }
  const { mode, id, istenen, n } = view;
  if (mode === 'kayit') return <KayitScreen key={n} c={c} initialId={id} istenen={istenen} onBack={back} />;
  if (mode === 'voucher') return <VoucherScreen key={n} c={c} openId={id} istenen={istenen} onBack={back} />;
  if (mode === 'eksik') return <EksikScreen key={n} c={c} initialId={id} istenen={istenen} onBack={back} />;
  if (mode === 'ayar') return <KontrolAyar c={c} onBack={back} />;
  if (mode === 'onay') return (<><div className="toolbar"><button type="button" className="btn ghost sm" onClick={back}>← Kontroller</button><strong>Onay bekleyenler</strong></div><OnayBekleyenler c={c} onOpen={go} /></>);
  return <KontrolGiris c={c} pendingCount={pendingCount} onAc={go} />;
}
