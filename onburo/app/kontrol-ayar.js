'use client';
/* Vardiya kontrolü ayarları: kayıt belgesi, voucher ve eksik bilgi tek ekranda */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { key } from '../lib/checkin/text';
import { codeKey } from '../lib/checkin/rooms';
import { defaultSettings, DEFAULT_RETENTION_DAYS } from '../lib/checkin/defaults';
import { TUR_ADI } from './kontrol-ortak';
import { RoomMap } from './checkin-map';
import { toast, errText, Field, Loading } from './ui';

export const DEFAULT_EXCLUDED = ['MICE', 'CASINO'];
const parseList = s => [...new Set(s.split(',').map(x => x.trim().toUpperCase()).filter(Boolean))];

export async function loadSettings() {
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
    retentionDays: Number(kv.retention_days) || DEFAULT_RETENTION_DAYS, twoPerson: kv.istisna_iki_kisi !== false,
    zorunlu: kv.zorunlu_kontroller || null
  };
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
  return (<>
    {!edit && <p className="meta">Ayarları yalnızca yönetici veya süpervizör değiştirebilir.</p>}
    <h2>Kayıt belgesi</h2>
    <div className="card">
  <label className="inline"><input type="checkbox" checked={two} disabled={!edit} onChange={e => setTwo(e.target.checked)} /> Kayıt belgesi istisnasını, kaydı açan kişiden farklı bir kullanıcı kapatsın</label>
      {edit && <button type="button" className="btn" disabled={busy} onClick={save}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button>}
    </div>
    <h2>Voucher</h2>
    <RoomMap rows={settings.roomMap} edit={edit} reload={reload} /><div className="card">
    <h2>Konsept eşleme</h2>
    <p className="meta">Voucher metninde aranan ifade (boşluksuz, büyük harf) → PMS "Pan Tipi" kodu. Sıra önemlidir: ilk eşleşen kazanır (ULTRAALLINCLUSIVE, ALLINCLUSIVE'den önce olmalı).</p>
    {list(cm, setCm, 'voucher_key', 'pms_code', 'Voucher ifadesi', 'PMS kodu')}
    <h2>Diğer</h2>
    <Field label="Voucher beklenmeyen acentalar" hint="Virgülle ayırın. Bu acentaların voucher'ı yüklenmediyse uyarı çıkmaz."><input value={ex} disabled={!edit} onChange={e => setEx(e.target.value)} /></Field>
    <Field label="Rapor saklama süresi (gün)" hint="Süresi dolan kayıtlar otomatik silinir. Onaylanan ve onay bekleyen raporlar 1 yıl saklanır."><input type="number" min="1" value={days} disabled={!edit} onChange={e => setDays(e.target.value)} /></Field>
    {edit && <button type="button" className="btn" disabled={busy} onClick={save}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button>}
  </div>
    <h2>Eksik bilgi</h2>
    <Marketler c={c} />
  </>);
}


function Marketler({ c }) {
  const [text, setText] = useState(null);
  const edit = !!c.isMgr;
  useEffect(() => {
    supabase.from('checkin_settings').select('value').eq('key', 'excluded_markets').maybeSingle()
      .then(({ data }) => setText((Array.isArray(data?.value) ? data.value : DEFAULT_EXCLUDED).join(', ')));
  }, []);
  const save = async () => {
    const { data, error } = await supabase.from('checkin_settings').upsert({ key: 'excluded_markets', value: parseList(text) }, { onConflict: 'key' }).select('key');
    if (error || !data?.length) { toast(error ? errText(error) : 'Kaydedilemedi (yetki).', { error: true }); return; }
    toast('Market ayarı kaydedildi.');
  };
  if (text === null) return <Loading />;
  return (<div className="card">
    <Field label="Kontrol edilmeyecek market kodları" hint="Virgülle ayırın (örn. MICE, CASINO). Listede olmayan her market kontrol edilir; yeni market kodları kendiliğinden kontrole girer."><input value={text} disabled={!edit} onChange={e => setText(e.target.value)} /></Field>
    {edit && <button type="button" className="btn" onClick={save}>Kaydet</button>}
  </div>);
}

/* Hangi kontrol hangi vardiyada devirden önce zorunlu */
function Zorunlu({ c, value }) {
  const edit = !!c.isMgr;
  const [v, setV] = useState(() => value || { kayit: ['A', 'B'], voucher: ['A', 'B'], eksik: ['A', 'B'] });
  const toggle = (tur, s) => setV(x => ({ ...x, [tur]: x[tur]?.includes(s) ? x[tur].filter(y => y !== s) : [...(x[tur] || []), s] }));
  const save = async () => {
    const { data, error } = await supabase.from('checkin_settings').upsert({ key: 'zorunlu_kontroller', value: v }, { onConflict: 'key' }).select('key');
    if (error || !data?.length) { toast(error ? errText(error) : 'Kaydedilemedi (yetki).', { error: true }); return; }
    toast('Zorunlu kontroller kaydedildi.');
  };
  return (<div className="card">
    <p className="meta">İşaretli vardiyada bu kontrol onaya gönderilmeden vardiya devredilemez. Başlatılıp bitirilmeyen kontrol her vardiyada devri durdurur.</p>
    {Object.keys(TUR_ADI).map(tur => (<div key={tur} className="inline">
      <span style={{ minWidth: 200 }}>{TUR_ADI[tur]}</span>
      {['A', 'B', 'C'].map(s => <label key={s} className="inline"><input type="checkbox" checked={!!v[tur]?.includes(s)} disabled={!edit} onChange={() => toggle(tur, s)} /> {s}</label>)}
    </div>))}
    {edit && <button type="button" className="btn" onClick={save}>Kaydet</button>}
  </div>);
}

export function KontrolAyar({ c, onBack }) {
  const [settings, setSettings] = useState(null);
  const reload = () => loadSettings().then(setSettings);
  useEffect(() => { reload(); }, []);
  return (<>
    <div className="toolbar"><button type="button" className="btn ghost sm" onClick={onBack}>← Kontroller</button><strong>Ayarlar</strong></div>
    {!settings ? <Loading /> : (<>
      {settings.fallback && <div className="notice is-warn" role="alert">Ayar tabloları okunamadı. Varsayılan ayarlar kullanılıyor.</div>}
      <h2>Vardiya devri için zorunlu kontroller</h2>
      <Zorunlu c={c} value={settings.zorunlu} />
      <SettingsTab c={c} settings={settings} reload={reload} />
    </>)}
  </>);
}
