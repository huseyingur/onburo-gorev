'use client';
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { seesTask } from '../lib/util';
import { PAGES } from './shell';
import { Loading, LoadError } from './ui';

/* Supabase tek istekte en fazla 1000 satır döndürür; sayfa sayfa hepsini al.
   Hata olursa fırlatılır: boş liste "görev yok" gibi görünmesin. */
const PAGE = 1000;
export async function fetchAll(make) {
  let all = [];
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await make().order('id').range(from, from + PAGE - 1);
    if (error) throw error;
    if (!data) break;
    all = all.concat(data);
    if (data.length < PAGE) break;
  }
  return all;
}
/* Yükleme / hata / veri durumu. deps değişince eski veri gösterilmez; yenilemede hata olursa eski veri ekranda kalır */
export function useLoad(load, ver, deps, empty = []) {
  const key = JSON.stringify(deps);
  const [state, setState] = useState({ data: empty, key: null, ok: false, error: null });
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    load().then(data => { if (live) setState({ data, key, ok: true, error: null }); })
      .catch(error => { if (live) setState(s => ({ data: s.key === key && s.ok ? s.data : empty, key, ok: s.key === key && s.ok, error })); });
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ver, attempt, key]);
  const loading = state.key !== key;
  const retry = () => { setState(s => ({ ...s, key: null, error: null })); setAttempt(a => a + 1); };
  const setData = f => setState(s => ({ ...s, data: f(s.data) }));
  return { data: loading ? empty : state.data, loading, ok: !loading && state.ok, error: loading ? null : state.error, retry, setData };
}
export function Loaded({ s, children, rows }) {
  if (s.loading) return <Loading rows={rows} />;
  if (s.error && !s.ok) return <LoadError error={s.error} onRetry={s.retry} />;
  return (<>
    {s.error && <div className="notice is-warn" role="alert">Güncelleme alınamadı; aşağıdaki liste eski olabilir. <button type="button" className="btn ghost sm" onClick={s.retry}>Tekrar dene</button></div>}
    {children}
  </>);
}
/* Her ekran kendi görev listesini ve not sayılarını tutar (ortak state yok, eski cevaplar yok sayılır) */
export function useTaskScreen(base, load, deps) {
  const s = useLoad(load, base.ver, deps);
  // Veritabanı yöneticiye her şeyi verir; önizlemede yönetim kategorisi ayrıca gizlenir
  const seen = s.data.filter(t => seesTask(base.me, t)); // ekip bazlı görünürlük (audience)
  const tasks = base.preview && !base.isMgr ? seen.filter(t => !base.catList.find(k => k.id === t.category_id)?.mgr_only) : seen;
  const [noteCounts, setNoteCounts] = useState({});
  const ids = tasks.map(t => t.id).join(',');
  useEffect(() => {
    if (!ids) { setNoteCounts({}); return; } // eslint-disable-line react-hooks/set-state-in-effect -- görev kalmayınca not sayıları boşaltılır
    let live = true;
    const list = ids.split(','); const chunks = [];
    for (let i = 0; i < list.length; i += 100) chunks.push(list.slice(i, i + 100));
    Promise.all(chunks.map(ch => supabase.from('task_notes').select('task_id').in('task_id', ch))).then(rs => {
      if (!live) return;
      const m = {}; rs.forEach(r => (r.data || []).forEach(x => { m[x.task_id] = (m[x.task_id] || 0) + 1; })); setNoteCounts(m);
    });
    return () => { live = false; };
  }, [ids, base.ver]);
  const patch = (id, f) => s.setData(ts => ts.map(x => x.id === id ? { ...x, ...f } : x));
  return [tasks, { ...base, noteCounts, patch }, s];
}
export function PageHead({ page, title, sub, children }) {
  return (
    <div className="pagehead">
      <div>
        {title !== false && <h1>{title || PAGES[page].label}</h1>}
        {sub && <p className="meta">{sub}</p>}
      </div>
      {children && <div className="pageactions">{children}</div>}
    </div>
  );
}
