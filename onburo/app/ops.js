'use client';
/* Operasyon panosu (gün / hafta): herkes okur. Veriler Weekly Setup'tan gelir. */
import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, addDays, monday, fmtD } from '../lib/util';
import { dayStats, CAPACITY } from '../lib/hotelstats';
import { Icon, Segmented, Loading, LoadError, Empty, DateInput } from './ui';

const VENUES = ['Fogo', 'Boulvard', 'Skyline'];
const PAGE = 1000; // Supabase tek istekte en çok bu kadar satır döndürür

const wx = c => c === 0 ? ['sun', 'Açık'] : c <= 2 ? ['partly', 'Parçalı bulutlu'] : c === 3 ? ['cloud', 'Kapalı'] : c <= 48 ? ['fog', 'Sisli']
  : c <= 57 ? ['rain', 'Çise'] : c <= 67 ? ['rain', 'Yağmurlu'] : c <= 77 ? ['snow', 'Karlı'] : c <= 82 ? ['rain', 'Sağanak'] : c <= 86 ? ['snow', 'Kar sağanağı'] : ['storm', 'Gök gürültülü'];

/* Hava durumu simgeleri: işletim sisteminden bağımsız, diğer çizgi simgelerle aynı dilde */
const CLOUD = 'M7 14h10a3.5 3.5 0 0 0 .5-6.96A5 5 0 0 0 7.2 6.5 3.8 3.8 0 0 0 7 14z';
const WX_ICONS = {
  sun: 'M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8z M12 2.5v2 M12 19.5v2 M2.5 12h2 M19.5 12h2 M5.3 5.3l1.4 1.4 M17.3 17.3l1.4 1.4 M5.3 18.7l1.4-1.4 M17.3 6.7l1.4-1.4',
  partly: 'M8.5 4.5v1.5 M3.8 6.4l1.1 1.1 M2.5 11h1.5 M13.2 6.4l-1.1 1.1 M8.5 7.5a3 3 0 0 0-2.6 4.5 M8.5 20h9a3.5 3.5 0 0 0 .5-6.96A5 5 0 0 0 8.2 12.5 3.8 3.8 0 0 0 8.5 20z',
  cloud: 'M7 19h10a3.5 3.5 0 0 0 .5-6.96A5 5 0 0 0 7.2 11.5 3.8 3.8 0 0 0 7 19z',
  fog: 'M4 8h16 M3 12h18 M6 16h12 M9 20h6',
  rain: CLOUD + ' M8 17.5l-1 2.5 M12 17.5l-1 2.5 M16 17.5l-1 2.5',
  snow: CLOUD + ' M8 18h.01 M12 18h.01 M16 18h.01 M10 21h.01 M14 21h.01',
  storm: CLOUD + ' M12.5 14.5l-2.5 3.5h4l-2.5 3.5',
};
const WxIcon = ({ kind, size = 44 }) => (
  <svg className="ic" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={kind === 'snow' ? 2.5 : 1.5} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false"><path d={WX_ICONS[kind]} /></svg>
);

function useWeather() {
  const [w, setW] = useState(null); // null: loading, false: failed
  useEffect(() => {
    let live = true;
    const load = () => fetch('https://api.open-meteo.com/v1/forecast?latitude=35.2875&longitude=33.8917&current=temperature_2m,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=Europe%2FNicosia&forecast_days=2')
      .then(r => (r.ok ? r.json() : Promise.reject())).then(j => live && setW(j)).catch(() => live && setW(x => x || false));
    load(); const t = setInterval(load, 30 * 60e3);
    return () => { live = false; clearInterval(t); };
  }, []);
  return w;
}

function Weather() {
  const w = useWeather();
  if (w === null) return <div className="ops-wx"><h2>Hava durumu</h2><span className="meta">Yükleniyor…</span></div>;
  if (!w) return <div className="ops-wx"><h2>Hava durumu</h2><span className="meta">Alınamadı.</span></div>;
  const d = w.daily; const [ic, txt] = wx(w.current.weather_code); const [ic2, txt2] = wx(d.weather_code[1]);
  const r = n => Math.round(n);
  return (
    <div className="ops-wx">
      <h2>Hava · Trikomo</h2>
      <div className="ops-wx-now"><span className="ops-wx-ic"><WxIcon kind={ic} /></span><b className="ops-big">{r(w.current.temperature_2m)}°</b></div>
      <span>{txt}</span>
      <span className="meta">En yüksek {r(d.temperature_2m_max[0])}° · en düşük {r(d.temperature_2m_min[0])}°</span>
      <span className="meta ops-wx-next">Yarın: <WxIcon kind={ic2} size={16} /> {txt2} · {r(d.temperature_2m_max[1])}° / {r(d.temperature_2m_min[1])}°</span>
      <a className="ops-wx-src" href="https://open-meteo.com/" target="_blank" rel="noreferrer">Veri: Open-Meteo (CC BY 4.0)</a>
    </div>
  );
}

function useWeekWeather() {
  const [w, setW] = useState(null); // null: loading, false: failed
  useEffect(() => {
    let live = true;
    const load = () => fetch('https://api.open-meteo.com/v1/forecast?latitude=35.2875&longitude=33.8917&daily=weather_code,temperature_2m_max,temperature_2m_min&timezone=Europe%2FNicosia&forecast_days=16&past_days=92')
      .then(r => (r.ok ? r.json() : Promise.reject())).then(j => live && setW(j)).catch(() => live && setW(x => x || false));
    load(); const t = setInterval(load, 30 * 60e3);
    return () => { live = false; clearInterval(t); };
  }, []);
  return w;
}

/* Haftalık görünümdeki gün kartlarının en altına konan kısa hava özeti */
function DayWx({ w, date }) {
  if (w === null) return <div className="meta ops-day-wx">Hava yükleniyor…</div>;
  if (!w) return <div className="meta ops-day-wx">Hava alınamadı.</div>;
  const i = w.daily.time.indexOf(date);
  if (i === -1) return null; // bu tarih için tahmin aralığı dışında
  const [ic, txt] = wx(w.daily.weather_code[i]);
  const r = n => Math.round(n);
  return (
    <div className="ops-day-wx">
      <WxIcon kind={ic} size={22} />
      <span>{txt}</span>
      <span className="meta">{r(w.daily.temperature_2m_max[i])}° / {r(w.daily.temperature_2m_min[i])}°</span>
    </div>
  );
}

export async function allReservations(ws, columns = '*') {
  const rows = [];
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await supabase.from('hotel_reservations').select(columns).eq('week_start', ws).order('id').range(from, from + PAGE - 1);
    if (error) return { error };
    rows.push(...data);
    if (data.length < PAGE) return { data: rows };
  }
}

/* Haftanın verisi; Pazar'ın "ertesi gün" bilgisi için bir gün fazlası alınır */
export function useWeek(ws, ver) {
  const [s, setS] = useState({ loading: true });
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    (async () => {
      const [rz, du, ev, vr, gd] = await Promise.all([
        allReservations(ws),
        supabase.from('duty_managers').select('*').gte('duty_date', ws).lte('duty_date', addDays(ws, 7)),
        supabase.from('hotel_events').select('*').gte('event_date', ws).lte('event_date', addDays(ws, 7)).order('start_time'),
        supabase.from('hotel_vip_rules').select('*'),
        supabase.from('beo_groups').select('name, agency, arrival, departure, status').lte('arrival', addDays(ws, 7)).gte('departure', ws)
      ]);
      if (!live) return;
      const error = rz.error || du.error || ev.error || vr.error || gd.error;
      setS(error ? { loading: false, error } : { loading: false, ws, rows: rz.data, duty: du.data, events: ev.data, rules: vr.data, groupDefs: gd.data });
    })();
    return () => { live = false; };
  }, [ws, ver, attempt]);
  const retry = useCallback(() => { setS({ loading: true }); setAttempt(a => a + 1); }, []);
  return [s, retry];
}

const longDay = (s, opts) => new Date(s + 'T00:00:00Z').toLocaleDateString('tr-TR', { ...opts, timeZone: 'UTC' });
const tone = score => (score >= 75 ? 'is-urgent' : score >= 55 ? 'is-late' : 'is-info');

export function OpsScreen({ c, Head }) {
  const [view, setView] = useState('week');
  const [date, setDate] = useState(todayStr());
  const ws = monday(date);
  const [d, retry] = useWeek(ws, c.ver);
  const week = view === 'week';
  const step = week ? 7 : 1;
  const current = week ? ws === monday(todayStr()) : date === todayStr();
  const sub = week ? `${fmtD(ws)} – ${fmtD(addDays(ws, 6))}` : longDay(date, { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric' });
  return (
    <div className="ops">
      <Head page="ops" sub={sub} />
      <div className="toolbar">
        <Segmented label="Görünüm" value={view} options={[['day', 'Gün'], ['week', 'Hafta']]} onChange={setView} />
        <div className="datenav">
          <button type="button" className="btn ghost icon" aria-label={week ? 'Önceki hafta' : 'Önceki gün'} onClick={() => setDate(addDays(date, -step))}><Icon name="left" /></button>
          <DateInput aria-label="Tarih" value={date} onChange={e => e.target.value && setDate(e.target.value)} />
          <button type="button" className="btn ghost icon" aria-label={week ? 'Sonraki hafta' : 'Sonraki gün'} onClick={() => setDate(addDays(date, step))}><Icon name="right" /></button>
        </div>
        {!current && <button type="button" className="btn ghost" onClick={() => setDate(todayStr())}>{week ? 'Bu hafta' : 'Bugün'}</button>}
      </div>
      {d.loading || (!d.error && d.ws !== ws) ? <Loading rows={4} />
        : d.error ? <LoadError error={d.error} onRetry={retry} />
        : week ? <Week d={d} ws={ws} isAdmin={c.isAdmin} onDay={x => { setDate(x); setView('day'); }} />
        : <Board d={d} date={date} isAdmin={c.isAdmin} />}
    </div>
  );
}

const NoList = ({ isAdmin }) => <Empty title="Bu hafta için rezervasyon listesi yok" action={isAdmin && <a className="btn" href="#setup">Kurulum sayfasına git</a>}>Liste yüklendiğinde rakamlar burada görünür.</Empty>;

function Week({ d, ws, isAdmin, onDay }) {
  const wk = useWeekWeather();
  if (!d.rows.length) return <NoList isAdmin={isAdmin} />;
  const days = Array.from({ length: 7 }, (_, i) => {
    const date = addDays(ws, i);
    const events = d.events.filter(e => e.event_date === date);
    return { date, events, duty: d.duty.find(x => x.duty_date === date), s: dayStats(d.rows, date, events.length, d.rules, d.groupDefs) };
  });
  // Groups arriving this week (shown when a day has no group)
  const weekArrivals = [...new Map(days.flatMap(x => x.s.groups)
    .filter(g => g.arrival >= ws && g.arrival <= addDays(ws, 6)).map(g => [g.key, g])).values()]
    .sort((a, b) => a.arrival.localeCompare(b.arrival));
  const total = f => days.reduce((n, x) => n + f(x.s), 0);
  const top = f => days.reduce((a, b) => (f(b.s) > f(a.s) ? b : a));
  const busy = top(s => s.score), full = top(s => s.occupancy);
  const name = x => longDay(x.date, { weekday: 'long' });
  return (<>
    <section className="card ops-sum">
      <Stat label="Ortalama doluluk" value={`%${Math.round(total(s => s.occupancy) / 7)}`} />
      <Stat label="Toplam giriş" value={total(s => s.arrivals.rooms)} />
      <Stat label="Toplam çıkış" value={total(s => s.departures.rooms)} />
      <Stat label="En yoğun gün" value={`${name(busy)} · ${busy.s.score}`} />
      <Stat label="En yüksek doluluk" value={`${name(full)} · %${full.s.occupancy}`} />
    </section>
    <div className="ops-week">
      {days.map(({ date, events, duty, s }) => (
        <section key={date} className={`card ops-day ${date === todayStr() ? 'is-today' : ''}`}>
          <button type="button" className="btn ghost sm block" onClick={() => onDay(date)} title="Günlük görünümü aç">{longDay(date, { weekday: 'short', day: 'numeric', month: 'short' })}</button>
          <div><b className="ops-big">{s.score}</b><span className={`badge ${tone(s.score)}`}>{s.level}</span></div>
          <div><span className="meta">Doluluk %{s.occupancy}</span><progress max={CAPACITY} value={s.occupied.rooms} aria-label="Doluluk" /></div>
          <dl>
            {[['Giriş', s.arrivals.rooms], ['Çıkış', s.departures.rooms], ['Hareket', s.arrivals.rooms + s.departures.rooms], ['Dolu oda', s.occupied.rooms],
              ...s.segments.map(x => [x.name, x.rooms]), ['VIP', s.vip.rooms], ['Balayı', s.honeymoon.rooms]].map(([k, v]) => <div key={k}><dt>{k}</dt><dd>{v}</dd></div>)}
          </dl>
          <div>
            <span className="meta">Gruplar</span>
            {s.groups.length
              ? s.groups.map(g => <div key={g.key} className="ops-chip"><b>{g.name}</b> <span className="meta">{g.status} · {g.rooms} oda</span></div>)
              : <div className="meta">
                  Bu gün grup yok.{' '}
                  {weekArrivals.length
                    ? <>Bu hafta giriş: {weekArrivals.map(g => `${g.name} (${ddmm(g.arrival)})`).join(', ')}</>
                    : 'Bu hafta giriş yapacak grup da yok.'}
                </div>}
          </div>
          <div><span className="meta">Nöbetçi müdür</span><div>{duty?.full_name || '—'}</div></div>
          {events.map(e => <div key={e.id} className="ops-chip"><b>{e.venue}</b> {e.start_time?.slice(0, 5)} {e.title}</div>)}
          <DayWx w={wk} date={date} />
        </section>
      ))}
    </div>
  </>);
}

function Board({ d, date, isAdmin }) {
  const tomorrow = addDays(date, 1);
  const events = d.events.filter(e => e.event_date === date);
  const next = d.events.filter(e => e.event_date === tomorrow);
  const s = d.rows.length ? dayStats(d.rows, date, events.length, d.rules, d.groupDefs) : null;
  const duty = d.duty.find(x => x.duty_date === date);
  const dutyNext = d.duty.find(x => x.duty_date === tomorrow);
  return (<>
    {!s && <NoList isAdmin={isAdmin} />}
    <div className="ops-top">
      {s && (
        <section className="card ops-flow">
          <div className="ops-score">
            <div>
              <h2>Yoğunluk skoru</h2>
              <p className="meta">Giriş %45 · Çıkış %25 · Doluluk %20 · Özel %10</p>
            </div>
            <div className="ops-score-val"><b className="ops-big">{s.score}</b><span className="meta">/ 100</span><span className={`badge ${tone(s.score)}`}>{s.level}</span></div>
          </div>
          <h2>Doluluk ve hareket</h2>
          <div className="ops-two">
            <Move title="Giriş" tone="is-in" m={s.arrivals} />
            <Move title="Çıkış" tone="is-out" m={s.departures} />
          </div>
          <div className="ops-occ">
            <div><b>Doluluk %{s.occupancy}</b> <span className="meta">({CAPACITY} oda)</span><progress max={CAPACITY} value={s.occupied.rooms} aria-label="Doluluk" /></div>
            <Stat label="Toplam hareket" value={s.arrivals.rooms + s.departures.rooms} />
            <Stat label="Dolu oda" value={s.occupied.rooms} />
          </div>
        </section>
      )}
      <div className="ops-side">
        <section className="card ops-duty">
          <h2>Nöbetçi müdür</h2>
          {duty ? <><b className="ops-name">{duty.full_name}</b><span className="meta">{duty.title}</span>{duty.phone && <a href={`tel:${duty.phone.replace(/\s/g, '')}`}>{duty.phone}</a>}</> : <span className="meta">Bu gün için kayıt yok.</span>}
          {dutyNext && <span className="meta">Ertesi gün: {dutyNext.full_name}</span>}
        </section>
        <section className="card"><Weather /></section>
      </div>
    </div>
    <div className="ops-grid">
      {s && (
        <div>
          <section className="card">
            <h2>Gün sonu dağılımı</h2>
            <Rows head={['Segment', 'Oda', 'Kişi']} rows={[...s.segments.map(x => [x.name, x.rooms, x.pax]), [<b key="t">Toplam</b>, <b key="r">{s.occupied.rooms}</b>, <b key="p">{s.occupied.pax}</b>]]} />
          </section>
          <section className="card">
            <h2>Grup bilgileri</h2>
            {s.groups.length
              ? <Rows head={['Acente / Grup', 'Giriş – Çıkış', 'Oda', 'Kişi']} rows={s.groups.map(g => [<><b>{g.name}</b><div className="meta">{g.agency} · {g.status}</div></>, `${ddmm(g.arrival)} – ${ddmm(g.departure)}`, g.rooms, g.pax])} />
              : <p className="meta">Bu gün grup yok.</p>}
          </section>
          <Fx />
        </div>
      )}
      {s && (
        <div>
          <GuestPanel vip={s.vip} honeymoon={s.honeymoon} />
        </div>
      )}
      <div>
        <section className="card">
          <h2>Günün etkinlikleri</h2>
          {VENUES.map(v => {
            const list = events.filter(e => e.venue === v);
            return (
              <div key={v} className="ops-event">
                <b>{v}</b>
                {list.length ? list.map(e => <div key={e.id}>{e.start_time?.slice(0, 5) || '—'} · {e.title}{e.kind && lower(e.title).includes(lower(e.kind)) ? null : <span className="meta"> {e.kind}</span>}</div>) : <div className="meta">Etkinlik yok</div>}
              </div>
            );
          })}
          {next.length > 0 && <p className="meta">Ertesi gün: {next.map(e => `${e.venue} – ${e.title}`).join(' · ')}</p>}
        </section>
      </div>
    </div>
  </>);
}

const lower = s => String(s || '').toLocaleLowerCase('tr');
const ddmm = s => `${s.slice(8)}/${s.slice(5, 7)}`;
const Stat = ({ label, value }) => <div><span className="meta">{label}</span><b className="ops-num">{value}</b></div>;

function Move({ title, tone, m }) {
  return (
    <div className={`ops-move ${tone}`}>
      <div><b>{title}</b><b className="ops-big">{m.rooms}</b><span>oda · {m.pax} kişi</span></div>
      <Rows head={['Dağılım', 'Oda', 'Kişi']} rows={m.split.map(x => [x.name, x.rooms, x.pax])} />
    </div>
  );
}

function Rows({ head, rows }) {
  return (
    <table className="ops-table">
      <thead><tr>{head.map(h => <th key={h}>{h}</th>)}</tr></thead>
      <tbody>{rows.map((r, i) => <tr key={i}>{r.map((x, j) => <td key={j}>{x}</td>)}</tr>)}</tbody>
    </table>
  );
}

function Fx() {
  const [d, setD] = useState(null);
  useEffect(() => { fetch('/api/kur').then(r => (r.ok ? r.json() : Promise.reject())).then(setD).catch(() => setD(false)); }, []);
  const f = n => n.toLocaleString('tr-TR', { minimumFractionDigits: 4, maximumFractionDigits: 4 });
  return (
    <section className="card">
      <h2>Döviz kurları <span className="meta">TCMB{d?.date ? ` · ${d.date}` : ''}</span></h2>
      {d === null ? <p className="meta">Yükleniyor…</p> : !d ? <p className="meta">Kurlar alınamadı.</p>
        : <Rows head={['Para birimi', 'Alış', 'Satış']} rows={d.rates.map(r => [`${r.code}/TRY`, f(r.buy), f(r.sell)])} />}
    </section>
  );
}

function GuestPanel({ vip, honeymoon }) {
  const [tab, setTab] = useState('vip');
  const g = tab === 'vip' ? vip : honeymoon;
  const title = tab === 'vip' ? 'VIP misafirler' : 'Balayı misafirleri';
  const fmt = s => <span className={`badge ${s === 'Giriş' ? 'is-ok' : s === 'Çıkış' ? 'is-late' : ''}`}>{s}</span>;
  return (
    <section className="card">
      <h2>Özel misafirler</h2>
      <Segmented label="Misafir türü" value={tab} onChange={setTab}
        options={[['vip', `VIP (${vip.list.length})`], ['honey', `Balayı (${honeymoon.list.length})`]]} />
      <p className="meta">{g.rooms} oda · {g.pax} kişi</p>
      {g.list.length
        ? <ul className="ops-list" tabIndex={0} aria-label={title}>{g.list.map(x => (
          <li key={x.id}><b>{x.room || '—'}</b><span>{x.name}{tab === 'vip' && <small className="meta"> · {x.tag}</small>}</span>{fmt(x.status)}</li>
        ))}</ul>
        : <p className="meta">Bu gün kayıt yok.</p>}
    </section>
  );
}
