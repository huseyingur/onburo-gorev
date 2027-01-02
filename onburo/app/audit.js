'use client';
import { useEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { fmtD, fmtDT, timeOf, dateOf, opDayStr, addDays } from '../lib/util';
import { WIKI_CATEGORIES } from '../lib/wiki/categories';
import { LINKLER } from '../lib/envanter/link';
import { Loading, LoadError, Empty, Field, Segmented, SearchBox, errText, DateInput } from './ui';
import { useLoad, Loaded } from './data';

const TABLES = { tasks: 'Görev', templates: 'Şablon', profiles: 'Kullanıcı', beo_groups: 'Grup', group_rules: 'Grup kuralı', task_items: 'Alt madde', cash_handovers: 'Kasa devri', announcements: 'Duyuru', announcement_files: 'Duyuru eki', assign_settings: 'Görev atama sistemi ayarı', duty_channels: 'Kanal', env_urun: 'Envanter ürünü', wiki_pages: 'Bilgi sayfası', egitim_programs: 'Eğitim programı', egitim_sections: 'Eğitim bölümü', egitim_subsections: 'Eğitim alt bölümü', egitim_assignments: 'Eğitim ataması', egitim_section_progress: 'Eğitim bölüm ilerlemesi' };
const ACTIONS = { INSERT: 'Eklendi', UPDATE: 'Değiştirildi', DELETE: 'Silindi' };
const FIELDS = { status: 'Durum', assignee: 'Sorumlu', title: 'Başlık', due_at: 'Son saat', due_date: 'Tarih', shift: 'Vardiya', description: 'Açıklama', cancel_reason: 'İptal sebebi',
  done: 'Yapıldı', label: 'Madde', role: 'Rol', active: 'Aktif', full_name: 'Ad', username: 'Kullanıcı adı', name: 'Ad', arrival: 'Giriş', departure: 'Çıkış', wristband: 'Bileklik',
  note: 'Not', rooms: 'Oda', pax: 'Kişi', sector: 'Sektör', company: 'Firma', agency: 'Acente', has_meeting: 'Toplantı', giver: 'Devreden', receiver: 'Alan', recurrence: 'Tekrar',
  weekdays: 'Günler', when_type: 'Ne zaman', offset_days: 'Gün farkı', category_id: 'Kategori', kind: 'Tür', agency_contact_name: 'Acente yetkilisi', agency_contact: 'Acente iletişim',
  meal_payer: 'Yemek', events: 'Etkinlikler', due_time: 'Saat', due_after_min: 'Vardiya başlangıcından süre (dk)', sort: 'Sıra', level: 'Derece', allowed_groups: 'Yapabilen gruplar', priority: 'Önem', body: 'Metin', version: 'Sürüm (yeniden onay)', archived_at: 'Arşiv', power: 'Rol gücü', user_group: 'Grup',
  auto_assigned: 'Plana göre atama', enabled: 'Açık', departments: 'Bölümler',
  category: 'Kategori', link: 'Bağlantı', blocks: 'İçerik', sort_order: 'Sıra', published_at: 'Yayın tarihi', published_by: 'Yayınlayan',
  target_days: 'Hedef süre (gün)', test_size: 'Test soru sayısı', program_id: 'Program', section_id: 'Bölüm',
  profile_id: 'Kişi', mentor_id: 'Mentor', backup_mentor_id: 'Yedek mentor', start_date: 'Başlangıç', closed_at: 'Kapanış', closed_reason: 'Kapanış nedeni',
  assignment_id: 'Atama', opened_at: 'Açılış', due_on: 'Hedef tarih', test_passed_at: 'Test geçildi', mentor_ok_at: 'Mentor onayı', mentor_ok_by: 'Onaylayan' };
const VALUES = { ...Object.fromEntries(WIKI_CATEGORIES.map(k => [k.key, k.one])), ...Object.fromEntries(Object.entries(LINKLER).map(([k, l]) => [k, l.label])), open: 'Açık', done: 'Tamamlandı', cancelled: 'İptal', admin: 'Yönetici', supervisor: 'Süpervizör', shift_leader: 'Shift Leader', receptionist: 'Resepsiyonist', santralist: 'Santralist', trainee: 'Trainee', manager: 'Manager', rezidans: 'Rezidans', bellboy: 'Bellboy', buggy: 'Buggy Driver', agency: 'Acente', guest: 'Misafir', normal: 'Normal', acil: 'Acil', tamamlandi: 'Tamamlandı', iptal: 'İptal' };
const ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/;

export function AuditScreen({ c }) {
  const [tab, setTab] = useState('log');
  return (<>
    <div className="tabs"><Segmented label="Görünüm" value={tab} onChange={setTab} options={[['log', 'Değişiklik kaydı'], ['done', 'Tamamlanan görevler'], ...(c.isAdmin ? [['err', 'Ekran hataları']] : [])]} /></div>
    {tab === 'log' ? <ChangeLog c={c} /> : tab === 'done' ? <DoneReport c={c} /> : <ErrorLog c={c} />}
  </>);
}

/* Kullanıcıların ekranında oluşan son 100 hata (app_errors; yalnızca Yönetici ve Manager okur) */
function ErrorLog({ c }) {
  const s = useLoad(async () => {
    const { data, error } = await supabase.from('app_errors').select('*').order('id', { ascending: false }).limit(100);
    if (error) throw error;
    return data;
  }, c.ver);
  return (
    <Loaded s={s}>
      {!s.data.length && <Empty title="Kayıtlı ekran hatası yok" />}
      {s.data.map(r => (
        <details className="card" key={r.id}>
          <summary><b>{r.message}</b><div className="meta">{fmtDT(r.at)} · {c.names[r.user_id] || 'Bilinmiyor'} · {r.page}</div></summary>
          <p className="meta" style={{ whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{r.stack || 'Ayrıntı yok'}</p>
        </details>
      ))}
    </Loaded>
  );
}

/* Kim hangi görevi tamamladı: tarih ve vardiya görevin kendi tarihi / vardiyasıdır */
function DoneReport({ c }) {
  const [from, setFrom] = useState(() => addDays(opDayStr(), -6)); const [to, setTo] = useState(opDayStr);
  const [shift, setShift] = useState(''); const [user, setUser] = useState(''); const [find, setFind] = useState('');
  const [rows, setRows] = useState(null); const [err, setErr] = useState(null); const [retry, setRetry] = useState(0);

  useEffect(() => {
    let live = true; setRows(null); setErr(null); // eslint-disable-line react-hooks/set-state-in-effect -- filtre değişince liste yeniden yüklenir; eski cevap yok sayılır
    (async () => {
      const all = [];
      for (let i = 0; ; i += 1000) {
        let q = supabase.from('tasks').select('id,title,shift,due_date,completed_at,completed_by').eq('status', 'done').gte('due_date', from).lte('due_date', to);
        if (shift) q = q.eq('shift', shift);
        const { data, error } = await q.order('due_date', { ascending: false }).order('completed_at', { ascending: false }).order('id').range(i, i + 999);
        if (!live) return;
        if (error) { setErr(error); return; }
        all.push(...data);
        if (data.length < 1000) break;
      }
      setRows(all);
    })();
    return () => { live = false; };
  }, [from, to, shift, retry, c.ver]);

  const nameOf = id => c.names[id] || 'Bilinmiyor';
  const q = find.trim().toLocaleLowerCase('tr');
  const list = (rows || []).filter(t => (!user || t.completed_by === user) && (!q || t.title.toLocaleLowerCase('tr').includes(q)));
  const totals = Object.entries(list.reduce((m, t) => { const n = nameOf(t.completed_by); m[n] = (m[n] || 0) + 1; return m; }, {})).sort((a, b) => b[1] - a[1]);
  const when = t => !t.completed_at ? '—' : dateOf(t.completed_at) === t.due_date ? timeOf(t.completed_at) : fmtDT(t.completed_at);

  return (<>
    <div className="grid">
      <Field label="Başlangıç"><DateInput value={from} max={to} onChange={e => e.target.value && setFrom(e.target.value)} /></Field>
      <Field label="Bitiş"><DateInput value={to} min={from} onChange={e => e.target.value && setTo(e.target.value)} /></Field>
      <Field label="Kullanıcı"><select value={user} onChange={e => setUser(e.target.value)}>
        <option value="">Tümü</option>
        {c.people.map(p => <option key={p.id} value={p.id}>{p.full_name || p.username}</option>)}
      </select></Field>
    </div>
    <div className="toolbar">
      <Segmented label="Vardiya" value={shift} onChange={setShift} options={[['', 'Tümü'], ['A', 'A'], ['B', 'B'], ['C', 'C']]} />
      <SearchBox value={find} onChange={setFind} label="Görev ara" />
    </div>
    {err && <LoadError error={err} onRetry={() => setRetry(retry + 1)} />}
    {!rows && !err && <Loading rows={4} />}
    {rows && !list.length && <Empty title="Bu filtrelerle tamamlanan görev yok" />}
    {!!list.length && <p className="meta">{list.length} görev · {totals.map(([n, k]) => `${n}: ${k}`).join(' · ')}</p>}
    {['A', 'B', 'C'].map(s => {
      const l = list.filter(t => t.shift === s);
      return l.length > 0 && (
        <section key={s} className="shiftblock">
          <h2>{s} Vardiyası <span className="count-quiet">{l.length}</span></h2>
          <table className="rtable">
            <thead><tr><th>Tarih</th><th>Görev</th><th>Tamamlayan</th><th>Saat</th></tr></thead>
            <tbody>{l.map(t => (
              <tr key={t.id}>
                <td className="nowrap" data-label="Tarih">{fmtD(t.due_date)}</td>
                <td className="lead">{t.title}</td>
                <td data-label="Tamamlayan">{nameOf(t.completed_by)}</td>
                <td className="nowrap" data-label="Saat">{when(t)}</td>
              </tr>))}
            </tbody>
          </table>
        </section>
      );
    })}
  </>);
}

function ChangeLog({ c }) {
  const [rows, setRows] = useState(null); const [table, setTable] = useState('');
  const [more, setMore] = useState(false); const [err, setErr] = useState(null); const [busy, setBusy] = useState(false);
  const PAGE = 100;

  const sira = useRef(0); // filtre hızlı değişirse eski cevap yenisinin üstüne yazmasın
  const load = async (before) => {
    const no = ++sira.current;
    setBusy(true); setErr(null);
    let q = supabase.from('audit_log').select('*').order('id', { ascending: false }).limit(PAGE);
    if (table) q = q.eq('table_name', table);
    if (before) q = q.lt('id', before);
    const { data, error } = await q;
    if (no !== sira.current) return;
    setBusy(false);
    if (error) { setErr(error); return; }
    setRows(r => (before ? [...(r || []), ...data] : data)); setMore(data.length === PAGE);
  };
  useEffect(() => { load(); }, [table, c.ver]); // eslint-disable-line react-hooks/exhaustive-deps, react-hooks/set-state-in-effect -- load her çizimde yeniden oluşur; filtre değişince baştan yükle; veri yükleme
  const pick = v => { setRows(null); setTable(v); };

  const val = v => {
    if (v === null || v === undefined || v === '') return '—';
    if (typeof v === 'boolean') return v ? 'Evet' : 'Hayır';
    if (Array.isArray(v)) return v.join(', ');
    if (typeof v === 'string') {
      if (c.names[v]) return c.names[v];
      if (ISO.test(v)) return fmtDT(v);
      return VALUES[v] || (v.length > 80 ? v.slice(0, 80) + '…' : v);
    }
    return String(v);
  };
  const detail = r => {
    if (r.action !== 'UPDATE' || !r.details) return null;
    // Sorumlu da değiştiyse "Plana göre atama" satırı gürültü olur; sorumlu değişmeden bayrak değiştiyse gösterilir
    return Object.entries(r.details).filter(([k]) => !(k === 'auto_assigned' && 'assignee' in r.details))
      .map(([k, v]) => (k === 'blocks' || !Array.isArray(v)
        // Bilgi sayfası içeriği denetim kaydına yazılmaz; yalnızca "değişti" notu vardır ([eski, yeni] çifti değil, val() dizileri birleştirir)
        ? <div key={k} className="meta">{FIELDS[k] || k}: <b>{typeof v === 'string' ? v : 'değişti'}</b></div>
        : <div key={k} className="meta">{FIELDS[k] || k}: {val(v[0])} → <b>{val(v[1])}</b></div>));
  };

  return (<>
    <p className="meta">Kayıtlar bir yıl saklanır. Günlük otomatik üretilen görevler kaydedilmez.</p>
    <div className="toolbar">
      <select value={table} onChange={e => pick(e.target.value)} aria-label="Kayıt türü">
        <option value="">Tüm kayıtlar</option>
        {Object.entries(TABLES).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
      </select>
    </div>
    {err && (rows ? <div className="notice is-warn" role="alert">Kayıtlar yüklenemedi: {errText(err)}</div> : <LoadError error={err} onRetry={() => load()} />)}
    {!rows && !err && <Loading rows={4} />}
    {rows && !rows.length && <Empty title="Kayıt yok" />}
    {!!rows?.length && (
      <table className="rtable">
        <thead><tr><th>Zaman</th><th>Kim</th><th>İşlem</th><th>Kayıt</th></tr></thead>
        <tbody>{rows.map(r => (
          <tr key={r.id}>
            <td className="nowrap" data-label="Zaman">{fmtDT(r.at)}</td>
            <td data-label="Kim">{r.actor_name || (r.actor ? c.names[r.actor] : '') || 'Sistem'}</td>
            <td data-label="İşlem">{ACTIONS[r.action]} · {TABLES[r.table_name] || r.table_name}</td>
            <td className="lead">{r.label || '—'}{detail(r)}</td>
          </tr>))}
        </tbody>
      </table>
    )}
    {more && <div className="actions"><button type="button" className="btn ghost" disabled={busy} onClick={() => load(rows[rows.length - 1].id)}>{busy ? 'Yükleniyor…' : 'Daha eski kayıtlar'}</button></div>}
  </>);
}
