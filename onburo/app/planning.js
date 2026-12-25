'use client';
/* Planlama altındaki sayfalar: izin istekleri, görev atama sistemi, vardiya planı */
import { useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr, monday, fmtD } from '../lib/util';
import { useLoad, Loaded, PageHead } from './data';
import { useLeaves, LeaveTab } from './leave';
import { AutoDialog } from './plan';
import { ShiftGen } from './shiftgen';
import { PlanExcel } from './planexcel';
import { ask } from './ui';

const rows = async q => { const { data, error } = await q; if (error) throw error; return data || []; };

export function LeavePage({ c }) {
  const leaves = useLeaves(c.me.id, c.ver);
  const s = useLoad(async () => ({
    abs: Object.fromEntries((await rows(supabase.from('absence_types').select('*').order('sort'))).map(t => [t.code, t])),
    staff: await rows(supabase.from('staff').select('id,full_name,department,profile_id,active'))
  }), c.ver, [], { abs: {}, staff: [] });
  return (<><PageHead page="leave" /><Loaded s={s}><LeaveTab c={c} leaves={leaves} absences={s.data.abs} staff={s.data.staff} /></Loaded></>);
}

export function AutoPage({ c }) {
  const s = useLoad(() => rows(supabase.from('staff').select('*')), c.ver, []);
  return (<><PageHead page="auto" /><Loaded s={s}><AutoDialog staff={s.data} onDone={c.bump} /></Loaded></>);
}

export function GenPage({ c }) {
  const [key, setKey] = useState(0);
  const [done, setDone] = useState('');
  const [week, setWeek] = useState(monday(todayStr()));
  const dirty = useRef(false);
  const canReplace = async () => !dirty.current || await ask({ title: 'Kaydedilmemiş değişiklikler var', body: 'Excel yüklerseniz taslakta elle yaptığınız değişiklikler silinir.', confirm: 'Devam et', cancel: 'Vazgeç', danger: true });
  return (<>
    <PageHead page="gen" />
    {done && <div className="notice" role="status">{fmtD(done)} haftasının planı yayınlandı. <a href="#plan">Shift sayfasında görün</a></div>}
    <PlanExcel c={c} canReplace={canReplace} onImported={w => { setWeek(w); setDone(''); setKey(k => k + 1); }} />
    <ShiftGen key={key} ws={week} onDirty={x => { dirty.current = x; }} onClose={() => setKey(k => k + 1)} onPublished={w => { setDone(w); c.bump(); }} />
  </>);
}
