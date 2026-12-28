'use client';
/* Üç vardiya kontrolünün ortak parçaları: başlık, filtre, bitirme penceresi, geçmiş listesi, aynı tarih sorusu */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { fmtDT } from '../lib/util';
import { DURUM } from '../lib/onay';
import { voucherIlerleme, kayitIlerleme, eksikIlerleme } from '../lib/kontrol/durum';
import { vardiyaListesi } from '../lib/kontrol/vardiya';
import { ayniTarihSec } from '../lib/kontrol/katil';
import { reconcile } from '../lib/kayit/verify';
import { fetchAll } from './data';
import { toast, errText, Field, Modal, Segmented, SearchBox, Loading, Empty, DateInput } from './ui';

export const TABLO = { kayit: 'kb_sessions', voucher: 'checkin_reports', eksik: 'eb_sessions' };
export const TUR_ADI = { kayit: 'Kayıt belgesi kontrolü', voucher: 'Voucher kontrolü', eksik: 'Eksik bilgi kontrolü' };
export const BADGE = { acik: 'is-info', bekliyor: 'is-new', geri: 'is-late', onaylandi: 'is-ok' };
export const trDate = d => (d ? d.split('-').reverse().join('.') : '—');

/* { kayıt id: { tamam, toplam } } */
export async function ilerlemeler(tur, ids) {
  if (!ids.length) return {};
  const all = async q => { const { data, error } = await fetchAll(q); if (error) throw error; return data; };
  const grup = (rows, k) => rows.reduce((m, r) => ((m[r[k]] ||= []).push(r), m), {});
  const out = {};
  if (tur === 'voucher') {
    const rows = grup(await all(() => supabase.from('checkin_report_rows').select('id,report_id,durum,takip_durumu').in('report_id', ids).order('id')), 'report_id');
    for (const id of ids) {
      const r = (rows[id] || []).map(x => ({ id: x.id, status: x.durum }));
      out[id] = voucherIlerleme(r, Object.fromEntries((rows[id] || []).map(x => [x.id, { s: x.takip_durumu }])));
    }
    return out;
  }
  const [sess, entries] = await Promise.all([
    all(() => supabase.from(TABLO[tur]).select(tur === 'kayit' ? 'id,pms' : 'id,items,guncel').in('id', ids).order('id')),
    all(() => supabase.from(tur === 'kayit' ? 'kb_entries' : 'eb_entries').select('*').in('session_id', ids).order('id'))
  ]);
  const by = grup(entries, 'session_id');
  for (const s of sess) out[s.id] = tur === 'kayit' ? kayitIlerleme(reconcile(s.pms, by[s.id] || [])) : eksikIlerleme(s.items, by[s.id] || [], s.guncel);
  return out;
}

export function KontrolBaslik({ tur, tarih, status, tamam, toplam, onBack, onBitir, bitirKapali, onPdf, onIptal, ek }) {
  const [why, setWhy] = useState(null); // iptal sebebi kutusu (null = kapalı)
  return (<>
    <div className="toolbar">
      <button type="button" className="btn ghost sm" onClick={onBack}>← Kontroller</button>
      <strong>{TUR_ADI[tur]} · {trDate(tarih)}</strong>
      <span className={`badge ${BADGE[status] || ''}`}>{DURUM[status]}</span>
      <span className="meta">{tamam}/{toplam} tamam</span>
    </div>
    <div className="toolbar">
      {onBitir && <button type="button" className="btn" disabled={bitirKapali} onClick={onBitir}>Bitir ve onaya gönder</button>}
      {onPdf && <button type="button" className="btn ghost" onClick={onPdf}>PDF indir</button>}
      {ek}
      {onIptal && why === null && <button type="button" className="btn ghost" onClick={() => setWhy('')}>İptal et</button>}
    </div>
    {onIptal && why !== null && (<div className="card inline">
      <input autoFocus aria-label="İptal sebebi" placeholder="İptal sebebi (zorunlu)" maxLength={300} value={why} onChange={e => setWhy(e.target.value)} style={{ minWidth: 240 }} />
      <button type="button" className="btn" disabled={!why.trim()} onClick={async () => { if (await onIptal(why.trim())) setWhy(null); }}>İptali onayla</button>
      <button type="button" className="btn ghost" onClick={() => setWhy(null)}>Vazgeç</button>
    </div>)}
  </>);
}

/* İptal: başarılıysa true */
export async function iptalEt(tur, id, sebep) {
  const { error } = await supabase.rpc('kontrol_iptal', { p_tur: tur, p_id: id, p_not: sebep });
  if (error) { toast(errText(error), { error: true }); return false; }
  toast('Kontrol iptal edildi.'); return true;
}

export function Filtre({ show, onShow, q, onQ, label }) {
  return (<div className="toolbar">
    <Segmented label="Göster" value={show} onChange={onShow} options={[['all', 'Tümü'], ['open', 'Açık'], ['done', 'Tamam']]} />
    <SearchBox value={q} onChange={onQ} label={label} />
  </div>);
}

/* acik: [{ key, ad, sebep }]. sebepZorunlu ise sebepsiz satır varken gönderilemez */
export function BitirModal({ tamam, acik, sebepZorunlu, onSebep, onGonder, onClose }) {
  const [sec, setSec] = useState(() => new Set(acik.filter(a => !a.sebep?.trim()).map(a => a.key)));
  const [text, setText] = useState(''); const [busy, setBusy] = useState(false);
  const sebepsiz = sebepZorunlu ? acik.filter(a => !a.sebep?.trim()).length : 0;
  const toggle = k => setSec(s => { const n = new Set(s); if (!n.delete(k)) n.add(k); return n; });
  const run = async fn => { setBusy(true); try { await fn(); } finally { setBusy(false); } };
  return (<Modal title="Kontrol bitirilsin mi?" subtitle={`${tamam} tamam, ${acik.length} açık`} onClose={onClose}>
    {!acik.length ? <p>Tüm satırlar tamam. Kontrol yönetici onayına gider.</p> : (<>
      <p className="meta">{sebepZorunlu ? 'Açık kalan her satır için sebep zorunludur.' : 'Açık kalan satırlar raporda görünür; sebep istenmez.'}</p>
      <div style={{ maxHeight: '40vh', overflow: 'auto' }}>
        {acik.map(a => (<div key={a.key} className="hn">
          {sebepZorunlu ? (<label className="inline"><input type="checkbox" checked={sec.has(a.key)} onChange={() => toggle(a.key)} /> {a.ad}</label>) : a.ad}
          {sebepZorunlu && <div className="meta">{a.sebep?.trim() || 'Sebep yok'}</div>}
        </div>))}
      </div>
      {sebepZorunlu && (<div className="inline">
        <input aria-label="Seçili satırlara sebep" placeholder="Seçili satırlara sebep" maxLength={300} value={text} onChange={e => setText(e.target.value)} style={{ minWidth: 220 }} />
        <button type="button" className="btn ghost sm" disabled={!text.trim() || !sec.size || busy} onClick={() => run(async () => { await onSebep([...sec], text.trim()); setSec(new Set()); setText(''); })}>Sebebi yaz</button>
      </div>)}
    </>)}
    <div className="actions">
      <button type="button" className="btn" disabled={busy || sebepsiz > 0} onClick={() => run(onGonder)}>Onaya gönder</button>
      <button type="button" className="btn ghost" onClick={onClose}>Vazgeç</button>
    </div>
  </Modal>);
}

/* Kontrol hangi vardiyanın? Saate göre seçili gelir, değiştirilebilir. value: { gun, vardiya } */
export function VardiyaSec({ value, onChange }) {
  const [list] = useState(() => vardiyaListesi(value).list);
  const k = x => `${x.gun}|${x.vardiya}`;
  return (<Field label="Vardiya" hint="Vardiya devrinde bu kontrol seçtiğiniz vardiyaya sayılır.">
    <select value={k(value)} onChange={e => onChange(list.find(x => k(x) === e.target.value))}>{list.map(x => <option key={k(x)} value={k(x)}>{trDate(x.gun)} · {x.vardiya} vardiyası</option>)}</select>
  </Field>);
}

export function AyniTarih({ tarih, kayit, ayniVardiya, ad, onKatil, onYeni, onClose }) {
  const katil = <button type="button" className={ayniVardiya ? 'btn' : 'btn ghost'} onClick={onKatil}>Mevcut olana katıl</button>;
  const yeni = <button type="button" className={ayniVardiya ? 'btn ghost' : 'btn'} onClick={onYeni}>Yeni aç</button>;
  return (<Modal title="Aynı tarihte açık kontrol var" subtitle={trDate(tarih)} onClose={onClose}>
    <p className="meta">Başlatan: {ad || '—'} · {trDate(kayit.vardiya_gunu)} {kayit.vardiya} vardiyası</p>
    <p>{ayniVardiya ? 'Yeni bir kontrol açmak yerine mevcut olana katılmanız önerilir.'
      : `Katılırsanız bu kontrol ${kayit.vardiya} vardiyasına sayılır. Sizin vardiyanız için yeni açın.`}</p>
    <div className="actions">{ayniVardiya ? <>{katil}{yeni}</> : <>{yeni}{katil}</>}</div>
  </Modal>);
}

/* Aynı kontrol tarihindeki açık / geri gönderilmiş kayıtlardan önerilecek olan (yoksa null) */
export async function ayniTarihKaydi(tur, tarih, v) {
  const { data, error } = await supabase.from(TABLO[tur]).select('id,created_by,vardiya_gunu,vardiya').eq('kontrol_tarihi', tarih).in('status', ['acik', 'geri']).order('created_at', { ascending: false });
  if (error) throw error;
  return ayniTarihSec(data, v);
}

/* Son 10 kayıt; tarih seçilirse o günün tüm kayıtları (iptaller dahil) */
export function KontrolGecmisi({ tur, c, onOpen }) {
  const [date, setDate] = useState(''); const [data, setData] = useState(null);
  useEffect(() => {
    let live = true;
    (async () => {
      const q = supabase.from(TABLO[tur]).select('id,created_at,created_by,kontrol_tarihi,status').order('created_at', { ascending: false });
      const { data: list, error } = await (date ? q.eq('kontrol_tarihi', date) : q.neq('status', 'iptal').limit(10));
      if (error) throw error;
      const il = await ilerlemeler(tur, list.map(x => x.id));
      if (live) setData({ date, list, il });
    })().catch(e => { if (live) { toast(errText(e), { error: true }); setData({ date, list: [], il: {} }); } });
    return () => { live = false; };
  }, [tur, date, c.ver]);
  const list = data?.date === date ? data.list : null;
  return (<>
    <h2>Geçmiş</h2>
    <div className="toolbar">
      <DateInput aria-label="Tarihe göre ara" value={date} onChange={e => setDate(e.target.value)} />
      {date ? <button type="button" className="btn ghost sm" onClick={() => setDate('')}>Son 10 kayda dön</button> : <span className="meta">Son 10 kayıt. Eskiler için tarih seçin.</span>}
    </div>
    {!list ? <Loading /> : !list.length ? <Empty title="Kayıt yok">{date ? `${trDate(date)} tarihinde kontrol yok.` : 'Henüz kontrol yapılmadı.'}</Empty> : (
      <table className="rtable"><thead><tr><th>Tarih</th><th>Başlatan</th><th>Oluşturulma</th><th>Durum</th><th>İlerleme</th><th /></tr></thead><tbody>
        {list.map(s => (<tr key={s.id}><td className="lead">{trDate(s.kontrol_tarihi)}</td><td data-label="Başlatan">{c.names[s.created_by] || '—'}</td><td data-label="Oluşturulma">{fmtDT(s.created_at)}</td>
          <td data-label="Durum"><span className={`badge ${BADGE[s.status] || ''}`}>{DURUM[s.status]}</span></td>
          <td data-label="İlerleme">{data.il[s.id] ? `${data.il[s.id].tamam}/${data.il[s.id].toplam}` : '—'}</td>
          <td className="act"><button type="button" className="btn sm" onClick={() => onOpen(s.id)}>{s.status === 'acik' || s.status === 'geri' ? 'Devam et' : 'Görüntüle'}</button></td></tr>))}
      </tbody></table>)}
  </>);
}
