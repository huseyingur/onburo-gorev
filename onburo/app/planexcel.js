'use client';
/* Plan oluştur sayfasındaki Excel bölümü: haftalık planı yükleme ve yayınlanmış planı indirme. */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { addDays, fmtD, monday, todayStr } from '../lib/util';
import { planXlsx } from '../lib/planexport';
import { dayStats } from '../lib/hotelstats';
import { fetchAll } from './data';
import { ImportDialog } from './plan';
import { toast, errText } from './ui';

async function download(ws) {
  const end = addDays(ws, 6);
  const [ty, st, pl, ds, nt, hr, hv, he] = await Promise.all([
    supabase.from('shift_types').select('*').order('sort'),
    supabase.from('staff').select('*').order('sort_order'),
    supabase.from('staff_plan').select('*').gte('plan_date', ws).lte('plan_date', end),
    supabase.from('daily_stats').select('*').gte('plan_date', ws).lte('plan_date', end),
    supabase.from('plan_notes').select('body').eq('week_start', ws).maybeSingle(),
    fetchAll(() => supabase.from('hotel_reservations').select('*').eq('week_start', ws)).catch(() => []),
    supabase.from('hotel_vip_rules').select('*'),
    supabase.from('hotel_events').select('*').gte('event_date', ws).lte('event_date', end)
  ]);
  const error = [ty, st, pl, ds, nt].find(x => x.error)?.error;
  if (error) throw error;
  if (!pl.data.length) return false;
  // Giriş / çıkış / oda sayıları ekrandaki "Hafta" görünümüyle aynı kaynaktan
  const stats = Object.fromEntries(ds.data.map(x => [x.plan_date, x]));
  if (hr?.length) for (let i = 0; i < 7; i++) {
    const day = addDays(ws, i);
    const x = dayStats(hr, day, (he.data || []).filter(e => e.event_date === day).length, hv.data || [], []);
    stats[day] = { checkin: x.arrivals.rooms, checkout: x.departures.rooms, occupied_rooms: x.occupied.rooms };
  }
  const bytes = planXlsx({ weekStart: ws, staff: st.data, rows: pl.data, types: Object.fromEntries(ty.data.map(t => [t.code, t])), stats, notes: nt.data?.body || '' });
  const url = URL.createObjectURL(new Blob([bytes], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' }));
  const a = document.createElement('a');
  a.href = url; a.download = `vardiya-plani-${ws}.xlsx`;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
  return true;
}

/* canReplace: yükleme öncesi onay (kaydedilmemiş taslak değişikliği varsa). onImported: yüklenen haftanın Pazartesi'si */
export function PlanExcel({ c, canReplace, onImported }) {
  const [ws, setWs] = useState(monday(todayStr()));
  const [types, setTypes] = useState(null); // dolu ise yükleme penceresi açık
  const [busy, setBusy] = useState(false);

  const openImport = async () => {
    if (!await canReplace()) return;
    const { data, error } = await supabase.from('shift_types').select('*');
    if (error) return toast(errText(error), { error: true });
    setTypes(Object.fromEntries(data.map(t => [t.code, t])));
  };
  const save = async () => {
    setBusy(true);
    try { if (!await download(ws)) toast(`${fmtD(ws)} – ${fmtD(addDays(ws, 6))} haftası için yayınlanmış plan yok.`, { error: true }); }
    catch (e) { toast(errText(e), { error: true }); }
    setBusy(false);
  };

  return (<>
    <div className="card">
      <h2>Excel yükle</h2>
      <p className="meta">Haftalık planı Excel dosyasından yükleyin. Dosya önce kontrol edilir; onaylamadan hiçbir şey kaydedilmez.</p>
      <p><button type="button" className="btn ghost" onClick={openImport}>Excel yükle</button></p>
    </div>
    <div className="card">
      <h2>Mevcut planı Excel olarak indir</h2>
      <p className="meta">Seçilen haftanın yayınlanmış planı indirilir (kaydedilmemiş ya da yayınlanmamış taslak dahil edilmez). Dosya düzenlenip yeniden yüklenebilir.</p>
      <p>
        <button type="button" className="btn ghost sm" aria-label="Önceki hafta" onClick={() => setWs(addDays(ws, -7))}>‹</button>{' '}
        <b>{fmtD(ws)} – {fmtD(addDays(ws, 6))}</b>{' '}
        <button type="button" className="btn ghost sm" aria-label="Sonraki hafta" onClick={() => setWs(addDays(ws, 7))}>›</button>{' '}
        <button type="button" className="btn ghost" disabled={busy} onClick={save}>{busy ? 'Hazırlanıyor…' : 'Excel indir'}</button>
      </p>
    </div>
    {types && <ImportDialog types={types} onClose={() => setTypes(null)} onDone={wk => { setTypes(null); c.bump(); if (wk) onImported(wk); }} />}
  </>);
}
