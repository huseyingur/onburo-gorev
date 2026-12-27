'use client';
/* Weekly Setup (Admin / Manager): rezervasyon listesi, nöbetçi müdür listesi, etkinlikler. */
import { useCallback, useEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, addDays, monday, fmtD, fmtDT } from '../lib/util';
import { readWorkbook } from '../lib/shiftplan';
import { parseReservations, parseDuty } from '../lib/hotelimport';
import { vipMatch, isHoneymoonValue } from '../lib/hotelstats';
import { normName } from '../lib/shiftplan';
import { allReservations } from './ops';
import { Field, Msg, Loading, LoadError, Empty, toast, ask, errText, DateInput, TimeInput } from './ui';

const VENUES = ['Fogo', 'Boulvard', 'Skyline'];
const KINDS = ['Konser', 'Party', 'Diğer'];
const XLSX = '.xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

function useSetup(ws, ver) {
  const [s, setS] = useState({ loading: true, error: null });
  const sira = useRef(0); // hafta hızlı değişirse eski haftanın cevabı yazılmasın
  const load = useCallback(async () => {
    const no = ++sira.current;
    const [im, du, ev, vr, rz] = await Promise.all([
      supabase.from('hotel_imports').select('*').eq('week_start', ws).maybeSingle(),
      supabase.from('duty_managers').select('*').gte('duty_date', todayStr()).order('duty_date').limit(7),
      supabase.from('hotel_events').select('*').gte('event_date', ws).lte('event_date', addDays(ws, 6)).order('event_date').order('start_time'),
      supabase.from('hotel_vip_rules').select('*').order('value'),
      allReservations(ws, 'vip,special,voucher,rooms')
    ]);
    if (no !== sira.current) return;
    const error = im.error || du.error || ev.error || vr.error || rz.error;
    setS(error ? { loading: false, error } : { loading: false, error: null, imp: im.data, duty: du.data, events: ev.data, rules: vr.data, rows: rz.data.filter(r => r.rooms > 0) });
  }, [ws]);
  useEffect(() => { load(); }, [load, ver]);
  return [s, load];
}

export function SetupScreen({ c, Head }) {
  const [ws, setWs] = useState(monday(todayStr()));
  const [d, reload] = useSetup(ws, c.ver);
  return (<>
    <Head page="setup" sub="Haftalık listeler ve etkinlikler · yalnızca Admin ve Manager" />
    <Field label="Hafta" hint={`${fmtD(ws)} – ${fmtD(addDays(ws, 6))}`}>
      <DateInput className="auto" value={ws} onChange={e => e.target.value && setWs(monday(e.target.value))} />
    </Field>
    {d.loading ? <Loading rows={3} /> : d.error ? <LoadError error={d.error} onRetry={reload} /> : (<>
      <ReservationCard imp={d.imp} onDone={w => { setWs(w); reload(); }} />
      <DutyCard duty={d.duty} onDone={reload} />
      <VipCard rules={d.rules} rows={d.rows} onDone={reload} />
      <EventsCard ws={ws} events={d.events} onDone={reload} />
    </>)}
  </>);
}

/* Dosya seçimi: önce okunur ve özetlenir, onaylanınca kaydedilir */
function useFile(parse) {
  const [s, setS] = useState({ data: null, name: '', err: '', busy: false });
  const [key, setKey] = useState(0);
  const pick = async e => {
    const f = e.target.files?.[0]; if (!f) return;
    setS({ data: null, name: f.name, err: '', busy: true });
    try { setS({ data: parse(await readWorkbook(await f.arrayBuffer())), name: f.name, err: '', busy: false }); }
    catch (x) { setS({ data: null, name: f.name, err: errText(x), busy: false }); }
  };
  const save = async (run, ok) => {
    setS(x => ({ ...x, busy: true, err: '' }));
    const { error } = await run();
    if (error) { setS(x => ({ ...x, busy: false, err: errText(error) })); return; }
    setS({ data: null, name: '', err: '', busy: false }); setKey(k => k + 1); ok();
  };
  return { ...s, key, pick, save };
}

function ReservationCard({ imp, onDone }) {
  const f = useFile(parseReservations);
  const p = f.data;
  const submit = () => f.save(
    () => supabase.rpc('import_reservations', { p: { week_start: p.weekStart, file_name: f.name, rows: p.rows } }),
    () => { toast('Rezervasyon listesi yüklendi.'); onDone(p.weekStart); });
  return (
    <div className="card">
      <h2>Rezervasyon listesi (haftalık)</h2>
      <p className="meta">{imp ? `Yüklü: ${imp.file_name} · ${imp.row_count} satır · ${fmtDT(imp.imported_at)}` : 'Bu hafta için liste yüklenmedi.'}</p>
      <Field label="Excel dosyası (.xlsx)" hint="Aynı haftanın eski listesi yenisiyle değiştirilir.">
        <input key={f.key} type="file" accept={XLSX} onChange={f.pick} disabled={f.busy} />
      </Field>
      <Msg>{f.err}</Msg>
      {p && (<>
        <div className="notice">Hafta: <b>{fmtD(p.weekStart)} – {fmtD(addDays(p.weekStart, 6))}</b> · {p.rows.length} satır · toplam {p.rooms} oda{p.skipped ? ` · tarihi okunamayan ${p.skipped} satır atlandı` : ''}</div>
        <div className="actions"><button type="button" className="btn" onClick={submit} disabled={f.busy}>Listeyi kaydet</button></div>
      </>)}
    </div>
  );
}

function DutyCard({ duty, onDone }) {
  const f = useFile(parseDuty);
  const p = f.data;
  const submit = () => f.save(
    () => supabase.from('duty_managers').upsert(p, { onConflict: 'duty_date' }),
    () => { toast('Nöbetçi müdür listesi yüklendi.'); onDone(); });
  return (
    <div className="card">
      <h2>Nöbetçi müdür listesi (aylık)</h2>
      {duty.length
        ? <table><thead><tr><th>Tarih</th><th>Ad Soyad</th><th>Görevi</th></tr></thead><tbody>{duty.map(x => <tr key={x.duty_date}><td>{fmtD(x.duty_date)}</td><td>{x.full_name}</td><td>{x.title}</td></tr>)}</tbody></table>
        : <p className="meta">Bugünden sonrası için nöbet kaydı yok.</p>}
      <Field label="Excel dosyası (.xlsx)" hint="Aynı tarihlerdeki kayıtlar güncellenir.">
        <input key={f.key} type="file" accept={XLSX} onChange={f.pick} disabled={f.busy} />
      </Field>
      <Msg>{f.err}</Msg>
      {p && (<>
        <div className="notice">{p.length} gün okundu: <b>{fmtD(p[0].duty_date)} – {fmtD(p[p.length - 1].duty_date)}</b></div>
        <div className="actions"><button type="button" className="btn" onClick={submit} disabled={f.busy}>Listeyi kaydet</button></div>
      </>)}
    </div>
  );
}

const VIP_FIELDS = [['vip', 'VIP kodu'], ['special', 'Özel durum'], ['voucher', 'Voucher']];

function VipCard({ rules, rows, onDone }) {
  const [busy, setBusy] = useState(false);
  const [voucher, setVoucher] = useState('');
  const [label, setLabel] = useState('');
  /* Listedeki değerler + kayıtlı kurallar; balayı kayıtları kendi bölümünde gösterilir */
  const options = field => {
    const out = new Map();
    const values = [...rules.filter(x => x.field === field).map(x => x.value),
      ...rows.flatMap(r => (field === 'special' ? String(r.special || '').split(/[,;/]/) : [r[field]]))];
    for (const raw of values) {
      const v = String(raw || '').trim();
      if (v && !isHoneymoonValue(v) && !out.has(normName(v))) out.set(normName(v), v);
    }
    return [...out.values()].sort((a, b) => a.localeCompare(b, 'tr'));
  };
  const saved = (field, v) => rules.filter(x => x.field === field && normName(x.value) === normName(v));
  const count = (field, value) => rows.filter(r => !isHoneymoonValue(r.vip) && !isHoneymoonValue(r.special) && vipMatch(r, { field, value })).length;
  const toggle = async (field, value, on, tag) => {
    setBusy(true);
    const { error } = on
      ? await supabase.from('hotel_vip_rules').upsert(tag ? { field, value, label: tag } : { field, value })
      : await supabase.from('hotel_vip_rules').delete().eq('field', field).in('value', saved(field, value).map(x => x.value));
    setBusy(false);
    if (error) { toast('Kaydedilemedi: ' + errText(error), { error: true }); return; }
    if (field === 'voucher') { setVoucher(''); setLabel(''); }
    onDone();
  };
  const pill = (field, v) => (
    <label key={v} className="pill">
      <input type="checkbox" checked={saved(field, v).length > 0} disabled={busy} onChange={e => toggle(field, v, e.target.checked)} />{v} ({count(field, v)})
    </label>
  );
  const short = v => v.trim().toLocaleUpperCase('tr').slice(0, 3);
  const rename = async (value, e) => {
    const next = short(e.target.value), prev = saved('voucher', value)[0]?.label || '';
    e.target.value = next;
    if (next === prev) return;
    const { error } = await supabase.from('hotel_vip_rules').update({ label: next }).eq('field', 'voucher').eq('value', value);
    if (error) { e.target.value = prev; toast('Kaydedilemedi: ' + errText(error), { error: true }); return; }
    toast('Etiket kaydedildi.'); onDone();
  };
  const typed = voucher.trim();
  return (
    <div className="card">
      <h2>VIP misafir kuralları</h2>
      <p className="meta">İşaretli değerlerden en az birine uyan misafirler VIP bölümünde görünür. Parantez içi: seçili haftadaki kayıt sayısı.</p>
      {VIP_FIELDS.map(([field, label]) => {
        const list = field === 'voucher' ? rules.filter(x => x.field === field).map(x => x.value) : options(field);
        return (
          <div key={field} className="field">
            <span className="label">{label}</span>
            <div className="pills" role="group" aria-label={label}>{list.length ? list.map(v => (field !== 'voucher' ? pill(field, v) : (
              <span key={v} className="pills">
                {pill(field, v)}
                <input key={saved(field, v)[0]?.label} className="auto" size={5} maxLength={3} placeholder="Etiket" aria-label={`${v} etiketi`}
                  defaultValue={saved(field, v)[0]?.label || ''} onBlur={e => rename(v, e)} onKeyDown={e => e.key === 'Enter' && e.target.blur()} />
              </span>
            ))) : <span className="meta">Kayıt yok</span>}</div>
          </div>
        );
      })}
      <form onSubmit={e => { e.preventDefault(); if (typed && !saved('voucher', typed).length) toggle('voucher', typed, true, short(label)); }}>
        <Field label="Voucher ekle" hint="Listeden seçin veya voucher metnini tam yazın.">
          <input list="vip-vouchers" value={voucher} onChange={e => setVoucher(e.target.value)} />
        </Field>
        <Field label="Listede görünecek etiket" hint="En çok 3 harf. Boş bırakılırsa VIP yazar." optional>
          <input className="auto" size={5} maxLength={3} value={label} onChange={e => setLabel(e.target.value)} />
        </Field>
        <datalist id="vip-vouchers">{options('voucher').map(v => <option key={v} value={v} />)}</datalist>
        <div className="actions"><button type="submit" className="btn" disabled={busy || !typed}>Ekle</button></div>
      </form>
    </div>
  );
}

const blank = date => ({ id: null, venue: VENUES[0], kind: KINDS[0], event_date: date, start_time: '', title: '' });

function EventsCard({ ws, events, onDone }) {
  const today = todayStr();
  const first = today >= ws && today <= addDays(ws, 6) ? today : ws;
  const [v, setV] = useState(blank(first));
  const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const [seenWs, setSeenWs] = useState(ws); // hafta değişince form sıfırlanır
  if (seenWs !== ws) { setSeenWs(ws); setV(blank(first)); }
  const set = k => e => setV(x => ({ ...x, [k]: e.target.value }));

  const submit = async e => {
    e.preventDefault(); setErr('');
    if (!v.title.trim()) { setErr('Sanatçı / etkinlik adını yazın.'); return; }
    setBusy(true);
    const row = { venue: v.venue, kind: v.kind, event_date: v.event_date, start_time: v.start_time || null, title: v.title.trim() };
    const { error } = v.id ? await supabase.from('hotel_events').update(row).eq('id', v.id) : await supabase.from('hotel_events').insert(row);
    setBusy(false);
    if (error) { setErr(errText(error)); return; }
    toast(v.id ? 'Etkinlik güncellendi.' : 'Etkinlik eklendi.'); setV(blank(v.event_date)); onDone();
  };
  const remove = async x => {
    if (!(await ask({ title: 'Etkinlik silinsin mi?', body: `${x.venue} · ${x.title}`, confirm: 'Sil', danger: true }))) return;
    const { error } = await supabase.from('hotel_events').delete().eq('id', x.id);
    if (error) { toast('Silinemedi: ' + errText(error), { error: true }); return; }
    if (v.id === x.id) setV(blank(first));
    onDone();
  };

  return (
    <div className="card">
      <h2>Etkinlikler</h2>
      <form onSubmit={submit}>
        <Field label="Lokasyon"><select value={v.venue} onChange={set('venue')}>{VENUES.map(x => <option key={x}>{x}</option>)}</select></Field>
        <Field label="Tür"><select value={v.kind} onChange={set('kind')}>{KINDS.map(x => <option key={x}>{x}</option>)}</select></Field>
        <Field label="Tarih"><DateInput required value={v.event_date} onChange={set('event_date')} /></Field>
        <Field label="Saat" optional><TimeInput value={v.start_time} onChange={set('start_time')} /></Field>
        <Field label="Sanatçı / etkinlik adı"><input value={v.title} onChange={set('title')} /></Field>
        <Msg>{err}</Msg>
        <div className="actions">
          <button type="submit" className="btn" disabled={busy}>{v.id ? 'Değişikliği kaydet' : 'Etkinlik ekle'}</button>
          {v.id && <button type="button" className="btn ghost" onClick={() => setV(blank(first))}>Vazgeç</button>}
        </div>
      </form>
      {events.length ? (
        <table>
          <thead><tr><th>Tarih</th><th>Lokasyon</th><th>Saat</th><th>Etkinlik</th><th><span className="meta">İşlem</span></th></tr></thead>
          <tbody>{events.map(x => (
            <tr key={x.id}>
              <td>{fmtD(x.event_date)}</td><td>{x.venue}</td><td>{x.start_time?.slice(0, 5) || '—'}</td><td>{x.title}</td>
              <td>
                <button type="button" className="btn ghost sm" onClick={() => setV({ ...x, start_time: x.start_time?.slice(0, 5) || '' })}>Düzenle</button>{' '}
                <button type="button" className="btn danger sm" onClick={() => remove(x)}>Sil</button>
              </td>
            </tr>
          ))}</tbody>
        </table>
      ) : <Empty title="Bu hafta etkinlik yok">Yukarıdaki formdan ekleyin.</Empty>}
    </div>
  );
}
