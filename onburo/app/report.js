'use client';
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, addDays, monday, fmtD } from '../lib/util';
import { Field } from './ui';
import { nameOf } from './common';
import { fetchAll, useLoad, Loaded, PageHead } from './data';
import { reportCsv } from '../lib/reportcsv';

/* Başlığa tıklayarak sıralanan tablo; telefonda her satır bir karta dönüşür */
export function useSort(initial) {
  const [sort, setSort] = useState({ key: initial, dir: 1 });
  const apply = (rows, get) => [...rows].sort((a, b) => {
    const x = get(a, sort.key); const y = get(b, sort.key);
    return (typeof x === 'number' ? x - y : String(x).localeCompare(String(y), 'tr')) * sort.dir;
  });
  const th = (key, label, num) => (
    <th className={num ? 'n' : undefined} aria-sort={sort.key === key ? (sort.dir > 0 ? 'ascending' : 'descending') : 'none'}>
      <button type="button" onClick={() => setSort(s => ({ key, dir: s.key === key ? -s.dir : num ? -1 : 1 }))}>{label}<span aria-hidden="true">{sort.key === key ? (sort.dir > 0 ? ' ↑' : ' ↓') : ''}</span></button>
    </th>
  );
  return { apply, th, sort, setSort };
}
const COLS = [['n', 'Toplam'], ['done', 'Tamamlanan'], ['open', 'Açık'], ['can', 'İptal'], ['late', 'Geciken']];
function ReportTable({ rows, title, filename }) {
  const { apply, th, sort, setSort } = useSort('name');
  const sorted = apply(rows, (r, k) => r[k]);
  // Dosya, ekrandaki sıralamayla iner
  const indir = () => {
    const url = URL.createObjectURL(new Blob([reportCsv(title, sorted)], { type: 'text/csv;charset=utf-8' }));
    const a = document.createElement('a');
    a.href = url; a.download = filename;
    document.body.appendChild(a); a.click(); a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  };
  return (
    <section className="shiftblock">
      <h2>{title}</h2>
      <button type="button" className="btn ghost" style={{ marginBottom: 'var(--s2)' }} onClick={indir} aria-label={`${title}: CSV indir`}>CSV indir</button>
      <div className="sortpick">
        <Field label="Sırala"><select value={sort.key} onChange={e => setSort({ key: e.target.value, dir: e.target.value === 'name' ? 1 : -1 })}><option value="name">Personel adı</option>{COLS.map(([k, l]) => <option key={k} value={k}>{l} (çoktan aza)</option>)}</select></Field>
      </div>
      <table className="rtable stats">
        <thead><tr>{th('name', 'Personel')}{COLS.map(([k, l]) => <Cell key={k}>{th(k, l, true)}</Cell>)}</tr></thead>
        <tbody>{sorted.map(r => (
          <tr key={r.id}><td className="lead">{r.name}</td>{COLS.map(([k, l]) => <td key={k} data-label={l} className={`n ${k === 'late' && r.late ? 'is-late' : ''}`}>{r[k]}</td>)}</tr>))}
        </tbody>
      </table>
    </section>
  );
}
const Cell = ({ children }) => children;
export function Report({ c }) {
  const today = todayStr(); const thisMon = monday(today); const lastMon = addDays(thisMon, -7);
  const s = useLoad(() => fetchAll(() => supabase.from('tasks').select('assignee,status,due_date,due_at').gte('due_date', lastMon).lte('due_date', addDays(thisMon, 6))), c.ver, [lastMon, thisMon]);
  const rows = s.data;
  const stat = (id, from) => {
    const l = rows.filter(t => t.assignee === id && t.due_date >= from && t.due_date <= addDays(from, 6));
    const n = l.length; const can = l.filter(t => t.status === 'cancelled').length; const done = l.filter(t => t.status === 'done').length;
    return { n, can, done, open: n - done - can, late: l.filter(t => t.status === 'open' && (t.due_at ? new Date(t.due_at) < new Date() : t.due_date < today)).length };
  };
  const table = (from, title) => <ReportTable filename={`personel-raporu-${from}.csv`} title={`${title} (${fmtD(from)} – ${fmtD(addDays(from, 6))})`} rows={c.people.filter(p => p.active).map(p => ({ id: p.id, name: nameOf(p), ...stat(p.id, from) }))} />;
  return (<>
    <PageHead page="report" title="Personel bazlı rapor" sub="Görevin ana sorumlusuna göre sayılır; alt maddeler dahil değildir." />
    <Loaded s={s}>{table(thisMon, 'Bu hafta')}{table(lastMon, 'Geçen hafta')}</Loaded>
  </>);
}
