'use client';
/* Vardiya planı: haftalık Excel planı uygulamada. Herkes okur; admin / süpervizör Excel yükler.
   Not: Pazartesi için yazılan C (gece) vardiyası Salı 00:00-08:00 arasıdır; "A + F" A'nın başlangıcından F'nin bitişine kadardır. */
import { Fragment, useEffect, useMemo, useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, addDays, monday, fmtD, zonedIso } from '../lib/util';
import { readWorkbook, parseWorkbook, rangeText, fmtClock, slotOf } from '../lib/shiftplan';
import { useLeaves, LeaveTab, covers } from './leave';
import { ShiftGen } from './shiftgen';
import { dayStats } from '../lib/hotelstats';
import { fetchAll } from './data';
import { compareStaff, groupOf, groupRank } from '../lib/staffsort';
import { fmtFull, seniority, age, daysToBirthday } from '../lib/staffcard';
import { Modal, Segmented, Field, Msg, Loading, LoadError, Empty, toast, ask, errText, useModalClean } from './ui';

const DAY = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
const dayName = s => DAY[(new Date(s + 'T00:00:00Z').getUTCDay() + 6) % 7];
const codeText = r => (r.absence_code || (r.end_code && r.end_code !== r.start_code ? `${r.start_code} + ${r.end_code}` : r.start_code));

/* Plan ya da personel eşleşmesi değişince atamayı yeniden dağıtır (ayar kapalıysa veritabanı hiçbir şey yapmaz).
   Varsayılan aralık: şu anki operasyon günü ile bugün. Yalnızca atanmamış ya da sistemin atadığı açık satırlara dokunur. */
const reapply = () => supabase.rpc('apply_plan_assignments');
const autoText = ({ data, error }) => {
  if (error) return `Görevler plana göre atanamadı: ${errText(error)}`;
  if (!data?.enabled) return '';
  const n = data.tasks + data.items;
  return `Plana göre ${n ? `${n} atama yapıldı` : 'yeni atama gerekmedi'}${data.cleared ? `, ${data.cleared} atama kaldırıldı` : ''}${data.unassigned ? `, ${data.unassigned} görev için uygun kişi yok` : ''}.`;
};

/* Satırın saat metni. C gibi ertesi gün başlayan vardiyada bunu açıkça yazar. */
function timeText(r, types) {
  const a = types[r.start_code], b = types[r.end_code || r.start_code];
  if (!a || !b) return '';
  return a.start_offset > 0 ? `${fmtClock(a.start_time, 0)}-${fmtClock(b.end_time, 0)} (ertesi gün)` : rangeText(a, b);
}

/* Plan, vardiya ve izin tiplerini yükler. c.ver değişince (canlı yenileme, içe aktarma) yeniden okunur. */
function usePlan(ws, ver, withNotes) {
  const [s, setS] = useState({ loading: true, error: null });
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    (async () => {
      const [ty, ab, st, pl, ds, nt, hr, hv, he] = await Promise.all([
        supabase.from('shift_types').select('*').order('sort'),
        supabase.from('absence_types').select('*').order('sort'),
        supabase.from('staff').select('*').order('sort_order'),
        // Bir gün öncesi de alınır: önceki günün C vardiyası bugün 00:00-08:00 arası sürer
        supabase.from('staff_plan').select('*').gte('plan_date', addDays(ws, -1)).lte('plan_date', addDays(ws, 6)),
        supabase.from('daily_stats').select('*').gte('plan_date', ws).lte('plan_date', addDays(ws, 6)),
        // Notlar yalnızca admin / süpervizöre açıktır (veritabanı kuralı da aynısını uygular)
        withNotes ? supabase.from('plan_notes').select('body').eq('week_start', ws).maybeSingle() : Promise.resolve({ data: null, error: null }),
        // Giriş / çıkış / doluluk / yoğunluk için Weekly Setup verisi (yoksa üst satırlar daily_stats'tan gelir)
        fetchAll(() => supabase.from('hotel_reservations').select('*').eq('week_start', ws)).catch(() => []),
        supabase.from('hotel_vip_rules').select('*'),
        supabase.from('hotel_events').select('*').gte('event_date', ws).lte('event_date', addDays(ws, 6))
      ]);
      if (!live) return;
      const error = [ty, ab, st, pl, ds, nt].find(x => x.error)?.error;
      if (error) { setS({ loading: false, error }); return; }
      setS({
        loading: false, error: null,
        types: Object.fromEntries((ty.data || []).map(t => [t.code, t])),
        absences: Object.fromEntries((ab.data || []).map(t => [t.code, t])),
        staff: st.data || [], rows: pl.data || [],
        stats: Object.fromEntries((ds.data || []).map(x => [x.plan_date, x])),
        notes: nt.data?.body || '',
        hot: { rows: hr || [], rules: hv.data || [], events: he.data || [] }
      });
    })();
    return () => { live = false; };
  }, [ws, ver, attempt, withNotes]);
  return [s, () => { setS(x => ({ ...x, loading: true, error: null })); setAttempt(a => a + 1); }];
}

/* ---------- Ekran ---------- */
export function PlanScreen({ c, Head }) {
  const [tab, setTab] = useState('today');
  const [date, setDate] = useState(todayStr());
  const [dept, setDept] = useState('');
  const [dlg, setDlg] = useState(null);
  const ws = monday(date);
  const [d, retry] = usePlan(ws, c.ver, c.isMgr);
  const leaves = useLeaves(c.me.id, c.ver);
  const waiting = c.isAdmin ? (leaves.list || []).filter(r => r.status === 'pending').length : 0;
  const step = tab === 'today' ? 1 : 7;
  const today = todayStr();

  const myStaff = d.staff?.find(s => s.profile_id === c.me.id);
  const depts = useMemo(() => [...new Set((d.staff || []).filter(s => s.active).map(s => s.department).filter(Boolean))], [d.staff]);
  const byStaff = useMemo(() => {
    const m = {};
    for (const r of d.rows || []) (m[r.staff_id] ||= {})[r.plan_date] = r;
    return m;
  }, [d.rows]);

  return (<>
    <Head page="plan" sub="Haftalık çalışma planı">
      {c.isMgr && <button type="button" className="btn ghost" onClick={() => setDlg('auto')}>Otomatik atama</button>}
      {c.isMgr && <button type="button" className="btn ghost" onClick={() => setDlg('gen')}>Otomatik plan</button>}
      {c.isMgr && <button type="button" className="btn ghost" onClick={() => setDlg('import')}>Excel yükle</button>}
      {tab === 'leave'
        ? <button type="button" className="btn ghost" onClick={() => setTab('today')}>‹ Plana dön</button>
        : <button type="button" className="btn" onClick={() => setTab('leave')}>{c.isAdmin ? `İzin talepleri${waiting ? ` (${waiting})` : ''}` : '+ İzin talebi'}</button>}
    </Head>
    {dlg === 'gen' && c.isMgr && <ShiftGen ws={ws} onClose={() => setDlg(null)} onPublished={w => { setDlg(null); setDate(w); c.bump(); }} />}

    <div className="toolbar">
      <Segmented label="Görünüm" value={tab} onChange={setTab} options={[['today', 'Gün'], ['mine', 'Planım'], ['week', 'Hafta']]} />
      {tab !== 'leave' && <div className="plannav">
        <button type="button" className="btn ghost sm" aria-label="Önceki" onClick={() => setDate(addDays(date, -step))}>‹</button>
        <button type="button" className="btn ghost sm" onClick={() => setDate(today)} disabled={tab === 'today' ? date === today : ws === monday(today)}>Bugün</button>
        <button type="button" className="btn ghost sm" aria-label="Sonraki" onClick={() => setDate(addDays(date, step))}>›</button>
        <b className="plantitle">{tab === 'today' ? `${fmtD(date)} ${dayName(date)}` : `${fmtD(ws)} – ${fmtD(addDays(ws, 6))}`}</b>
      </div>}
      {(tab === 'today' || tab === 'week') && depts.length > 1 && (
        <select className="auto" aria-label="Bölüm" value={dept} onChange={e => setDept(e.target.value)}>
          <option value="">Tüm bölümler</option>
          {depts.map(x => <option key={x}>{x}</option>)}
        </select>
      )}
    </div>

    {d.loading && !d.types && <Loading rows={3} />}
    {d.error && <LoadError error={d.error} onRetry={retry} />}
    {d.types && !d.error && tab === 'leave' && <LeaveTab c={c} leaves={leaves} absences={d.absences} />}
    {d.types && !d.error && tab !== 'leave' && !d.rows.some(r => r.plan_date >= ws && r.plan_date <= addDays(ws, 6)) && (
      <Empty title="Bu hafta için plan yüklenmemiş">{c.isMgr ? 'Sağ üstteki "Excel yükle" ile haftalık planı yükleyebilirsiniz.' : 'Plan yayınlandığında burada görünür.'}</Empty>
    )}
    {d.types && !d.error && tab !== 'leave' && d.rows.some(r => r.plan_date >= ws && r.plan_date <= addDays(ws, 6)) && (<>
      {tab === 'today' && <DayView d={d} date={date} dept={dept} today={today} myId={myStaff?.id} />}
      {tab === 'mine' && <MineView d={d} ws={ws} staff={myStaff} byStaff={byStaff} today={today} />}
      {tab === 'week' && <WeekView d={d} ws={ws} dept={dept} byStaff={byStaff} today={today} myId={myStaff?.id} isMgr={c.isMgr} leaves={c.isAdmin ? leaves.list || [] : []} />}
    </>)}

    {dlg === 'import' && <ImportDialog types={d.types || {}} onClose={() => setDlg(null)} onDone={wk => { setDlg(null); if (wk) setDate(wk); c.bump(); }} />}
    {dlg === 'auto' && <AutoDialog staff={d.staff || []} onClose={() => setDlg(null)} onDone={() => { setDlg(null); c.bump(); }} />}
  </>);
}

const Chip = ({ r, types, absences }) => {
  if (r.absence_code) return <span className={`pchip is-abs ${r.absence_code === 'OFF' ? 'is-off' : ''}`} title={absences[r.absence_code]?.label}>{r.absence_code}</span>;
  return <span className="pchip" title={timeText(r, types)}>{codeText(r)}</span>;
};
const Extras = ({ r }) => (<>
  {r.block && <span className="badge is-info">{r.block} blok</span>}
  {r.uncertain && <span className="badge is-late" title="Excel'de soru işareti var">?</span>}
</>);

/* Şu an vardiyada olanlar (Kıbrıs saatine göre, ertesi güne taşan vardiyalar dahil) */
function onDutyNow(d, dept) {
  const now = Date.now(); const out = [];
  for (const r of d.rows) {
    if (r.absence_code) continue;
    const sl = slotOf(r, d.types); if (!sl) continue;
    if (now >= Date.parse(zonedIso(sl.startDate, sl.startTime)) && now < Date.parse(zonedIso(sl.endDate, sl.endTime))) out.push(r);
  }
  const st = Object.fromEntries(d.staff.map(s => [s.id, s]));
  return out.map(r => ({ r, s: st[r.staff_id] })).filter(x => x.s && (!dept || x.s.department === dept));
}

function DayView({ d, date, dept, today, myId }) {
  const st = Object.fromEntries(d.staff.map(s => [s.id, s]));
  const rows = d.rows.filter(r => r.plan_date === date && st[r.staff_id] && (!dept || st[r.staff_id].department === dept))
    .sort((a, b) => st[a.staff_id].sort_order - st[b.staff_id].sort_order);
  const work = rows.filter(r => !r.absence_code);
  const away = rows.filter(r => r.absence_code);
  const groups = new Map();
  for (const r of work) { const k = codeText(r); (groups.get(k) || groups.set(k, []).get(k)).push(r); }
  const order = k => { const [a, b] = k.split(' + '); return (d.types[a]?.sort ?? 99) * 10 + (b ? d.types[b]?.sort ?? 9 : 0); };
  const stats = d.stats[date];
  const duty = date === today ? onDutyNow(d, dept) : null;

  return (<>
    {stats && (stats.checkin != null || stats.checkout != null || stats.occupied_rooms != null) && (
      <div className="statrow">
        {stats.checkin != null && <div><b>{stats.checkin}</b><span>Giriş (C/in)</span></div>}
        {stats.checkout != null && <div><b>{stats.checkout}</b><span>Çıkış (C/out)</span></div>}
        {stats.occupied_rooms != null && <div><b>{stats.occupied_rooms}</b><span>Dolu oda</span></div>}
      </div>
    )}
    {duty && (
      <div className="card">
        <h2>Şu an vardiyada <span className="badge is-ok">{duty.length}</span></h2>
        {duty.length ? <div className="namechips">{duty.map(({ r, s }) => <span key={s.id} className={s.id === myId ? 'is-me' : ''}>{s.full_name} <small>{codeText(r)}</small></span>)}</div>
          : <p className="meta">Şu anda planda vardiyada görünen kimse yok.</p>}
      </div>
    )}
    {[...groups].sort((a, b) => order(a[0]) - order(b[0])).map(([k, list]) => (
      <details key={k} className="plangroup" open>
        <summary><span className="pchip">{k}</span> <span>{timeText(list[0], d.types)}</span> <span className="badge">{list.length}</span></summary>
        <ul className="planlist">
          {list.map(r => { const s = st[r.staff_id]; return (
            <li key={r.staff_id} className={s.id === myId ? 'is-me' : ''}>
              <b>{s.full_name}</b><span className="meta">{s.title}{s.department ? ` · ${s.department}` : ''}</span><Extras r={r} />
            </li>); })}
        </ul>
      </details>
    ))}
    {!!away.length && (
      <details className="plangroup">
        <summary><span>İzinli / dışarıda</span> <span className="badge">{away.length}</span></summary>
        <ul className="planlist">
          {away.map(r => { const s = st[r.staff_id]; return (
            <li key={r.staff_id} className={s.id === myId ? 'is-me' : ''}>
              <b>{s.full_name}</b><span className="meta">{s.title}</span><Chip r={r} types={d.types} absences={d.absences} /><span className="meta">{d.absences[r.absence_code]?.label}</span>
            </li>); })}
        </ul>
      </details>
    )}
    {!rows.length && <Empty title="Bu gün için kayıt yok" />}
  </>);
}

function MineView({ d, ws, staff, byStaff, today }) {
  if (!staff) return <Empty title="Hesabınız personel listesiyle eşleşmedi">Planınızı görebilmek için yöneticinizin hesabınızı plandaki adınızla eşleştirmesi gerekir.</Empty>;
  return (
    <div className="card">
      <h2>{staff.full_name}</h2>
      <ul className="planlist">
        {Array.from({ length: 7 }, (_, i) => addDays(ws, i)).map(dt => {
          const r = byStaff[staff.id]?.[dt];
          return (
            <li key={dt} className={dt === today ? 'is-me' : ''}>
              <b>{dayName(dt)}</b><span className="meta">{fmtD(dt)}</span>
              {r ? <><Chip r={r} types={d.types} absences={d.absences} /><span className="meta">{r.absence_code ? d.absences[r.absence_code]?.label : timeText(r, d.types)}</span><Extras r={r} /></> : <span className="meta">—</span>}
            </li>
          );
        })}
      </ul>
    </div>
  );
}

function WeekView({ d, ws, dept, byStaff, today, myId, isMgr, leaves }) {
  const asked = (s, x) => s.profile_id && leaves.find(r => r.user_id === s.profile_id && ['pending', 'approved'].includes(r.status) && covers(r, x));
  const dates = Array.from({ length: 7 }, (_, i) => addDays(ws, i));
  const inWeek = new Set((d.rows || []).filter(r => r.plan_date >= ws).map(r => r.staff_id));
  const list = d.staff.filter(s => (s.active || inWeek.has(s.id)) && (!dept || s.department === dept)).sort(compareStaff);
  const depts = [...new Set(list.map(groupOf))].sort((a, b) => groupRank(a) - groupRank(b));
  const ds = dates.map(x => (d.hot?.rows?.length ? dayStats(d.hot.rows, x, d.hot.events.filter(e => e.event_date === x).length, d.hot.rules, []) : null));
  const lines = [['checkin', 'Giriş'], ['checkout', 'Çıkış'], ['occupied_rooms', 'Gün sonu oda']];
  const val = (i, k) => (ds[i] ? { checkin: ds[i].arrivals.rooms, checkout: ds[i].departures.rooms, occupied_rooms: ds[i].occupied.rooms }[k] : d.stats[dates[i]]?.[k]);
  return (<>
    <div className="tscroll">
      <table className="plantable">
        <thead>
          <tr><th className="sticky">Ad Soyad</th>{dates.map(x => <th key={x} className={x === today ? 'is-today' : ''}>{dayName(x).slice(0, 3)}<br /><small>{fmtD(x)}</small></th>)}</tr>
          {lines.some(([k]) => dates.some((x, i) => val(i, k) != null)) && <>
            {lines.map(([k, l]) => <tr key={k} className="statline"><th className="sticky">{l}</th>{dates.map((x, i) => <td key={x}>{val(i, k) ?? ''}</td>)}</tr>)}
            {ds.some(Boolean) && <tr className="statline"><th className="sticky">Yoğunluk</th>{dates.map((x, i) => <td key={x}>{ds[i] ? <><b>{ds[i].score}</b><br /><small>{ds[i].level}</small></> : ''}</td>)}</tr>}
          </>}
        </thead>
        <tbody>
          {depts.map(dp => (<Fragment key={dp}>
            <tr className="deptrow"><th className="sticky" colSpan={8}>{dp || 'Diğer'}</th></tr>
            {list.filter(s => groupOf(s) === dp).map(s => (
              <tr key={s.id} className={s.id === myId ? 'is-me' : ''}>
                <th className="sticky" scope="row">{s.full_name}<small>{s.title}</small>{!s.active && <small> · ayrıldı</small>}</th>
                {dates.map(x => { const r = byStaff[s.id]?.[x]; return (
                  <td key={x} className={x === today ? 'is-today' : ''}>
                    {r ? <><Chip r={r} types={d.types} absences={d.absences} />{r.block && <small>{r.block} Blok</small>}{r.uncertain && <small>?</small>}</> : null}
                    {asked(s, x) && <small className={`badge ${asked(s, x).status === 'pending' ? 'is-new' : 'is-ok'}`} title={asked(s, x).status === 'pending' ? 'Bekleyen talep' : 'Onaylı talep'}>{asked(s, x).code}{asked(s, x).status === 'pending' ? ' ?' : ' ✓'}</small>}
                  </td>); })}
              </tr>
            ))}
          </Fragment>))}
        </tbody>
      </table>
    </div>
    {d.notes && isMgr && <div className="card"><h2>Notlar</h2><p className="pre">{d.notes}</p></div>}
  </>);
}

/* ---------- Excel yükleme (önizlemeli) ---------- */
function ImportDialog({ types, onClose, onDone }) {
  const clean = useModalClean();
  const [busy, setBusy] = useState(false); const [err, setErr] = useState('');
  const [fileName, setFileName] = useState(''); const [plans, setPlans] = useState(null);
  const [info, setInfo] = useState(null);       // { staffByKey, existing }
  const [sel, setSel] = useState(new Set()); const [notes, setNotes] = useState({}); const [deact, setDeact] = useState(new Set());

  const pick = async e => {
    const f = e.target.files?.[0]; if (!f) return;
    setErr(''); setBusy(true); setPlans(null);
    try {
      const sheets = await readWorkbook(await f.arrayBuffer());
      const parsed = parseWorkbook(sheets, { shiftCodes: Object.keys(types).length ? Object.keys(types) : undefined });
      const ok = parsed.filter(p => !p.skip);
      if (!ok.length) throw new Error(parsed[0]?.skip || 'Dosyada haftalık plan bulunamadı.');
      const [st, ex] = await Promise.all([
        supabase.from('staff').select('id,full_name,name_key,active'),
        supabase.from('staff_plan').select('plan_date').gte('plan_date', ok.map(p => p.weekStart).sort()[0]).lte('plan_date', addDays(ok.map(p => p.weekStart).sort().at(-1), 6))
      ]);
      if (st.error || ex.error) throw (st.error || ex.error);
      setPlans(parsed); setFileName(f.name);
      setInfo({ staffByKey: Object.fromEntries(st.data.map(s => [s.name_key, s])), all: st.data, existing: ex.data.map(x => x.plan_date) });
      setSel(new Set(ok.map(p => p.weekStart)));
      setNotes(Object.fromEntries(ok.map(p => [p.weekStart, p.notes.join('\n')])));
      const keys = new Set(ok.flatMap(p => p.staff.map(s => s.nameKey)));
      setDeact(new Set(st.data.filter(s => s.active && !keys.has(s.name_key)).map(s => s.id)));
    } catch (x) { setErr(errText(x)); } finally { setBusy(false); }
  };

  const ok = (plans || []).filter(p => !p.skip && sel.has(p.weekStart));
  const keys = new Set(ok.flatMap(p => p.staff.map(s => s.nameKey)));
  const fresh = info ? [...new Map(ok.flatMap(p => p.staff).filter(s => !info.staffByKey[s.nameKey]).map(s => [s.nameKey, s])).values()] : [];
  const back = info ? ok.flatMap(p => p.staff).filter(s => info.staffByKey[s.nameKey] && !info.staffByKey[s.nameKey].active) : [];
  const missing = info ? info.all.filter(s => s.active && !keys.has(s.name_key)) : [];
  const legendWarn = (p) => p.legend.filter(l => types[l.code] && rangeText(types[l.code], types[l.code]) !== l.range)
    .map(l => `${l.code} vardiyası Excel'de ${l.range}, sistemde ${rangeText(types[l.code], types[l.code])}.`);

  const submit = async () => {
    setErr(''); setBusy(true);
    const payload = {
      file_name: fileName,
      weeks: ok.map(p => ({
        week_start: p.weekStart, notes: notes[p.weekStart] || '',
        stats: p.dates.map((dt, i) => ({ date: dt, checkin: p.stats.checkin[i], checkout: p.stats.checkout[i], occupied: p.stats.occ[i] }))
          .filter(x => x.checkin != null || x.checkout != null || x.occupied != null),
        staff: p.staff.map(s => ({
          name: s.name, title: s.title, dept: s.dept, sort: s.sort,
          days: s.days.filter(Boolean).map(x => ({ date: x.date, start: x.start || null, end: x.end || null, absence: x.code || null, block: x.block || null, uncertain: !!x.uncertain }))
        }))
      })),
      deactivate: missing.filter(s => deact.has(s.id)).map(s => s.id)
    };
    const { data, error } = await supabase.rpc('import_shift_plan', { p: payload });
    if (error) { setBusy(false); setErr(errText(error)); return; }
    const auto = await reapply(); // plan değişti: bugünkü görevler yeni plana göre yeniden dağıtılır (ayar açıksa)
    setBusy(false);
    clean(); toast(`Plan yüklendi: ${data.staff} personel, ${data.rows} günlük kayıt${data.deactivated ? `, ${data.deactivated} personel pasif yapıldı` : ''}. ${autoText(auto)}`.trim(), auto.error ? { error: true } : {});
    onDone(payload.weeks[0]?.week_start);
  };

  return (
    <Modal title="Haftalık planı Excel'den yükle" subtitle="Dosya önce kontrol edilir; onaylamadan hiçbir şey kaydedilmez." onClose={onClose}>
      <Field label="Excel dosyası (.xlsx)" hint="Her hafta ayrı sayfa olabilir. Yüklenen haftanın eski planı yenisiyle değiştirilir.">
        <input type="file" accept=".xlsx,application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" onChange={pick} disabled={busy} data-autofocus />
      </Field>
      <Msg>{err}</Msg>
      {busy && !plans && <Loading rows={2} />}

      {plans && plans.map(p => p.skip ? (
        <div key={p.sheet} className="notice is-warn">Sayfa "{p.sheet}" atlandı: {p.skip}</div>
      ) : (
        <div key={p.sheet} className="card">
          <label className="toggle">
            <input type="checkbox" checked={sel.has(p.weekStart)} onChange={e => setSel(s => { const n = new Set(s); e.target.checked ? n.add(p.weekStart) : n.delete(p.weekStart); return n; })} />
            <b>{p.sheet}</b> <span className="meta">{fmtD(p.weekStart)} – {fmtD(p.dates[6])} · {p.staff.length} personel · {p.staff.reduce((n, s) => n + s.days.filter(Boolean).length, 0)} günlük kayıt</span>
          </label>
          {info.existing.some(x => x >= p.weekStart && x <= p.dates[6]) && <div className="notice is-warn">Bu hafta için daha önce plan yüklenmiş; yüklerseniz yenisiyle değiştirilir.</div>}
          {[...p.warnings, ...legendWarn(p)].map((w, i) => <div key={i} className="notice is-warn">{w}</div>)}
          <Field label="Notlar (Excel'in sağındaki serbest notlar)" optional wide>
            <textarea rows={Math.min(8, Math.max(3, (notes[p.weekStart] || '').split('\n').length))} value={notes[p.weekStart] || ''} onChange={e => setNotes(n => ({ ...n, [p.weekStart]: e.target.value }))} />
          </Field>
        </div>
      ))}

      {plans && !!fresh.length && <div className="notice"><span><b>Yeni personel ({fresh.length}):</b> {fresh.map(s => s.name).join(', ')}</span></div>}
      {plans && !!back.length && <div className="notice"><span><b>Yeniden aktif edilecek:</b> {back.map(s => s.name).join(', ')}</span></div>}
      {plans && !!missing.length && (
        <div className="card">
          <h2>Dosyada olmayan personel ({missing.length})</h2>
          <p className="meta">Plan güncel geldiği için bunlar ayrılmış sayılır. İşaretliler pasif yapılır (geçmiş planları silinmez, uygulama hesapları ayrıca Kullanıcılar sayfasından kapatılır).</p>
          {missing.map(s => (
            <label key={s.id} className="toggle"><input type="checkbox" checked={deact.has(s.id)} onChange={e => setDeact(x => { const n = new Set(x); e.target.checked ? n.add(s.id) : n.delete(s.id); return n; })} />{s.full_name}</label>
          ))}
        </div>
      )}

      {plans && (
        <div className="actions">
          <button type="button" className="btn ghost" onClick={onClose}>Vazgeç</button>
          <button type="button" className="btn" onClick={submit} disabled={busy || !ok.length}>{busy ? 'Yükleniyor…' : `${ok.length} haftayı yükle`}</button>
        </div>
      )}
    </Modal>
  );
}

/* ---------- Personel: uygulama hesabı eşleştirme ve pasif / aktif ---------- */
export function StaffPage({ c }) {
  const [list, setList] = useState(null); const [err, setErr] = useState(''); const [all, setAll] = useState(false); const [card, setCard] = useState(null);
  const load = () => supabase.from('staff').select('*').order('sort_order').then(({ data, error }) => { if (error) setErr(errText(error)); else setList(data); });
  useEffect(() => { load(); }, []);
  const save = async (s, patch) => {
    const { data, error } = await supabase.from('staff').update(patch).eq('id', s.id).select('id');
    if (error || !data?.length) { toast('Kaydedilemedi: ' + (error ? errText(error) : 'yetkiniz yok.'), { error: true }); return; }
    load(); c.bump();
    // Hesap eşleşmesi ya da aktiflik değişti: kişi otomatik atama havuzuna girer ya da çıkar
    const auto = await reapply();
    const text = autoText(auto);
    if (text && (auto.error || auto.data.tasks + auto.data.items + auto.data.cleared > 0)) { toast(text, auto.error ? { error: true } : {}); c.bump(); }
  };
  const taken = new Set((list || []).map(s => s.profile_id).filter(Boolean));
  return (
    <div className="card">
      <p className="hint">Uygulama hesabını plandaki kişiyle eşleştirin; kişi 'Planım' ekranında kendi planını görür. İşe giriş tarihi, aynı görevdeki kişilerin sıralamasında kullanılır.</p>
      <Msg>{err}</Msg>
      {!list && !err && <Loading rows={3} />}
      {list && (<>
        <label className="toggle"><input type="checkbox" checked={all} onChange={e => setAll(e.target.checked)} />Ayrılanları da göster</label>
        <table className="plantable staffedit">
          <thead><tr><th>Ad Soyad</th><th>Uygulama hesabı</th><th>İşe giriş</th><th /></tr></thead>
          <tbody>
            {[...list].filter(s => all || s.active).sort((a, b) => groupRank(groupOf(a)) - groupRank(groupOf(b)) || compareStaff(a, b)).map(s => (
              <tr key={s.id} className={s.active ? '' : 'is-off'}>
                <th scope="row">{s.full_name}<small>{s.title}{s.department ? ` · ${s.department}` : ''}</small></th>
                <td>
                  <select aria-label={`${s.full_name} hesabı`} value={s.profile_id || ''} onChange={e => save(s, { profile_id: e.target.value || null })}>
                    <option value="">— eşleşmedi —</option>
                    {c.people.filter(p => p.active && (!taken.has(p.id) || p.id === s.profile_id)).map(p => <option key={p.id} value={p.id}>{p.full_name || p.username}</option>)}
                  </select>
                </td>
                <td><input type="date" aria-label={`${s.full_name} işe giriş tarihi`} value={s.hired_on || ''} onChange={e => save(s, { hired_on: e.target.value || null })} /></td>
                <td>
                  {c.isAdmin && <button type="button" className="btn ghost sm" onClick={() => setCard(s)}>Kart</button>}{' '}
                  <button type="button" className="btn ghost sm" onClick={async () => {
                    if (s.active && !(await ask({ title: `${s.full_name} ayrıldı olarak işaretlensin mi?`, body: 'Geçmiş planları kalır; yeni haftalarda listelenmez. Excel\'de tekrar görünürse otomatik aktif olur.', confirm: 'Ayrıldı yap', danger: true }))) return;
                    save(s, { active: !s.active });
                  }}>{s.active ? 'Ayrıldı' : 'Aktif et'}</button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </>)}
      {card && c.isAdmin && <StaffCard s={card} c={c} onClose={() => setCard(null)} onSaved={load} />}
    </div>
  );
}

/* ---------- Personel kartı (yalnızca admin / manager) ---------- */
function StaffCard({ s, c, onClose, onSaved }) {
  return (
    <Modal title={s.full_name} subtitle={`${s.title || ''}${s.department ? ` · ${s.department}` : ''}`} onClose={onClose}>
      <CardBody s={s} c={c} onSaved={onSaved} />
    </Modal>
  );
}
function CardBody({ s, c, onSaved }) {
  const clean = useModalClean();
  const today = todayStr();
  const [row, setRow] = useState(null); const [hired, setHired] = useState(s.hired_on || '');
  const [edit, setEdit] = useState(false); const [f, setF] = useState({}); const [err, setErr] = useState(''); const [busy, setBusy] = useState(false);
  useEffect(() => {
    supabase.from('staff_private').select('*').eq('staff_id', s.id).maybeSingle()
      .then(({ data, error }) => { if (error) setErr(errText(error)); else setRow(data || {}); });
  }, [s.id]);
  const set = k => e => setF(x => ({ ...x, [k]: e.target.value }));
  const startEdit = () => { setErr(''); setF({ phone: row.phone || '', email: row.email || '', housing: row.housing || '', birth_date: row.birth_date || '', notes: row.notes || '', hired_on: hired }); setEdit(true); };
  const save = async () => {
    const phone = f.phone.trim(), email = f.email.trim();
    if (phone && !/^[+()\d\s-]{7,20}$/.test(phone)) return setErr('Telefon numarası geçersiz.');
    if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return setErr('E-posta adresi geçersiz.');
    setBusy(true); setErr('');
    const rec = { staff_id: s.id, phone: phone || null, email: email || null, housing: f.housing.trim() || null, birth_date: f.birth_date || null, notes: f.notes.trim() || null };
    let { error } = await supabase.from('staff_private').upsert(rec);
    if (!error && (f.hired_on || '') !== hired) ({ error } = await supabase.from('staff').update({ hired_on: f.hired_on || null }).eq('id', s.id));
    setBusy(false);
    if (error) return setErr(errText(error));
    clean(); toast('Kart kaydedildi');
    setRow({ ...rec, updated_by: c.me.id, updated_at: new Date().toISOString() }); setHired(f.hired_on || ''); setEdit(false); onSaved();
  };
  if (!row) return err ? <Msg>{err}</Msg> : <Loading rows={3} />;
  const left = daysToBirthday(row.birth_date, today), sen = seniority(hired, today), yrs = age(row.birth_date, today);
  const by = c.people.find(p => p.id === row.updated_by);
  const initials = (s.full_name || '').split(' ').slice(0, 2).map(w => w[0]).join('');
  const Row = ({ l, children }) => <div className="sc-row"><span className="hint">{l}</span><span>{children || '—'}</span></div>;
  const fld = (l, k, p) => <label className="sc-fld">{l}<input value={f[k]} onChange={set(k)} {...p} /></label>;
  return (<>
    <div className="sc-top"><div className="sc-av">{initials}</div><div><b>{s.full_name}</b><div className="hint">{s.title}{s.department ? ` · ${s.department}` : ''}</div></div></div>
    <div className="sc-badges">
      <span className={`badge ${s.active ? 'is-ok' : ''}`}>{s.active ? 'Aktif' : 'Ayrıldı'}</span>
      {sen && <span className="badge">Kıdem: {sen}</span>}
      {left != null && left <= 30 && <span className="badge is-new">{left === 0 ? 'Bugün doğum günü' : `Doğum günü ${left} gün sonra`}</span>}
    </div>
    <Msg>{err}</Msg>
    {!edit ? (<>
      <div className="sc-sec"><h3>İletişim</h3>
        <Row l="Telefon">{row.phone && <a href={`tel:${row.phone.replace(/[^\d+]/g, '')}`}>{row.phone}</a>}</Row>
        <Row l="E-posta">{row.email && <a href={`mailto:${row.email}`}>{row.email}</a>}</Row></div>
      <div className="sc-sec"><h3>Lojman</h3><div className="sc-note">{row.housing || '—'}</div></div>
      <div className="sc-sec"><h3>Tarihler</h3>
        <Row l="İşe giriş">{hired && fmtFull(hired)}</Row>
        <Row l="Doğum tarihi">{row.birth_date && `${fmtFull(row.birth_date)} · ${yrs} yaş`}</Row></div>
      <div className="sc-sec"><h3>Personel notları</h3><div className="sc-note">{row.notes || '—'}</div>
        {row.updated_at && <div className="hint">Son güncelleme: {by ? by.full_name || by.username : '—'} · {fmtFull(row.updated_at.slice(0, 10))}</div>}</div>
      <div className="sc-sec" style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}><span className="hint">🔒 Yalnızca admin ve manager görür</span><button type="button" className="btn" onClick={startEdit}>Düzenle</button></div>
    </>) : (<>
      <div className="sc-sec"><h3>İletişim</h3>{fld('Telefon', 'phone', { type: 'tel', inputMode: 'tel' })}{fld('E-posta', 'email', { type: 'email' })}</div>
      <div className="sc-sec"><h3>Lojman</h3><label className="sc-fld"><textarea rows={2} value={f.housing} onChange={set('housing')} placeholder="Örn. B Blok, oda 214" /></label></div>
      <div className="sc-sec"><h3>Tarihler</h3><div className="sc-grid">{fld('İşe giriş', 'hired_on', { type: 'date' })}{fld('Doğum tarihi', 'birth_date', { type: 'date' })}</div></div>
      <div className="sc-sec"><h3>Personel notları</h3><label className="sc-fld"><textarea rows={4} maxLength={2000} value={f.notes} onChange={set('notes')} /></label></div>
      <div className="sc-sec" style={{ display: 'flex', justifyContent: 'space-between' }}>
        <button type="button" className="btn ghost" disabled={busy} onClick={() => { clean(); setEdit(false); setErr(''); }}>Vazgeç</button>
        <button type="button" className="btn" disabled={busy} onClick={save}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button></div>
    </>)}
  </>);
}

/* ---------- Otomatik görev atama ayarı (admin / süpervizör) ---------- */
function AutoDialog({ staff, onClose, onDone }) {
  const [cfg, setCfg] = useState(null); const [err, setErr] = useState(''); const [busy, setBusy] = useState(false);
  useEffect(() => {
    supabase.from('assign_settings').select('enabled,departments').eq('id', 1).maybeSingle().then(({ data, error }) => {
      if (error) setErr(errText(error));
      else if (!data) setErr('Ayar bulunamadı. migration_v23.sql uygulanmış mı?');
      else setCfg(data);
    });
  }, []);
  // Hesabı bağlı personelin bölümleri (hesabı olmayan kişiye görev atanamaz)
  const counts = {};
  for (const s of staff) if (s.active && s.profile_id && s.department) counts[s.department] = (counts[s.department] || 0) + 1;
  const names = [...new Set([...Object.keys(counts), ...(cfg?.departments || [])])].sort((a, b) => a.localeCompare(b, 'tr'));
  const set = f => setCfg(x => ({ ...x, ...f })); // değişiklik yapılınca Modal "kaydedilmedi" uyarısını kendisi izler
  const toggleDept = (n, on) => set({ departments: on ? [...cfg.departments, n] : cfg.departments.filter(x => x !== n) });

  const save = async () => {
    if (cfg.enabled && !cfg.departments.length) { setErr('En az bir bölüm seçin.'); return; }
    setErr(''); setBusy(true);
    const { data, error } = await supabase.from('assign_settings').update({ enabled: cfg.enabled, departments: cfg.departments }).eq('id', 1).select('id');
    if (error || !data?.length) { setBusy(false); setErr('Kaydedilemedi: ' + (error ? errText(error) : 'yetkiniz yok.')); return; }
    const auto = await reapply(); // açıldıysa hemen uygulanır; kapalıysa hiçbir şey yapmaz
    setBusy(false);
    toast(`Otomatik atama ${cfg.enabled ? 'açık' : 'kapalı'}. ${autoText(auto)}`.trim(), auto.error ? { error: true } : {});
    onDone();
  };

  return (
    <Modal title="Otomatik görev atama" subtitle="Atanmamış tekrarlayan görevler ve checklist maddeleri, o günkü shift planındaki kişilere dengeli dağıtılır." onClose={onClose}>
      <Msg>{err}</Msg>
      {!cfg && !err && <Loading rows={2} />}
      {cfg && (<>
        <label className="toggle"><input type="checkbox" checked={cfg.enabled} onChange={e => set({ enabled: e.target.checked })} data-autofocus /><b>Shift planına göre otomatik ata</b></label>
        <div className="field">
          <span className="label">Hangi bölümlerin personeline atansın?</span>
          <div className="pills" role="group" aria-label="Bölümler">
            {names.map(n => (
              <label key={n} className="pill">
                <input type="checkbox" checked={cfg.departments.includes(n)} onChange={e => toggleDept(n, e.target.checked)} />
                {n} <span className="meta">{counts[n] || 0} hesaplı kişi</span>
              </label>
            ))}
          </div>
          <div className="hint">Plandaki bir kişiye atama yapılabilmesi için "Personel" ekranında uygulama hesabıyla eşleşmiş olması gerekir.</div>
        </div>
        <div className="notice"><span>
          <b>Nasıl çalışır?</b> O gün izinli olmayan kişiler arasından, aynı vardiyada o gün en az görevi olana verilir. Rol gücü görev derecesinden düşük olan kişiye verilmez; yönetim kategorisindeki görevler resepsiyonistlere verilmez.
          Yarım vardiyalar (D, E, F, M…) en çok örtüştükleri vardiyaya sayılır. Elle atadığınız görevlere dokunulmaz; elle değiştirdiğiniz atama sonradan değişmez.
          Her sabah, plan yüklenince, personel eşleşmesi değişince ve bu pencerede kaydedince çalışır. Biten vardiyaların görevlerine dokunulmaz.
        </span></div>
        <div className="actions">
          <button type="button" className="btn ghost" onClick={onClose}>Vazgeç</button>
          <button type="button" className="btn" onClick={save} disabled={busy}>{busy ? 'Kaydediliyor…' : cfg.enabled ? 'Kaydet ve uygula' : 'Kaydet'}</button>
        </div>
      </>)}
    </Modal>
  );
}

/* ---------- Personel yönetimi menüsündeki sayfalar ---------- */
const goPlan = () => { window.location.hash = 'plan'; };
export function AutoPage({ c }) {
  const [staff, setStaff] = useState(null);
  useEffect(() => { supabase.from('staff').select('*').order('sort_order').then(({ data }) => setStaff(data || [])); }, []);
  return staff ? <AutoDialog staff={staff} onClose={goPlan} onDone={() => { c.bump(); goPlan(); }} /> : <Loading rows={3} />;
}
export function LeavesPage({ c }) {
  const leaves = useLeaves(c.me.id, c.ver);
  const [abs, setAbs] = useState(null);
  useEffect(() => { supabase.from('absence_types').select('*').order('sort').then(({ data }) => setAbs(Object.fromEntries((data || []).map(t => [t.code, t])))); }, []);
  return abs ? <LeaveTab c={c} leaves={leaves} absences={abs} /> : <Loading rows={3} />;
}
export function AutoPlanPage({ c }) {
  return <ShiftGen ws={monday(todayStr())} onClose={goPlan} onPublished={() => { c.bump(); goPlan(); }} />;
}
