/* Kanal sorumluluğunun veri erişimi. Dağıtımı asıl veritabanı tazeler (v72); ekran açılışı en çok 10 dakikada bir yedekler. */
import { supabase } from '../supabase';
import { opDayStr, addDays } from '../util';
import { createThrottle } from './throttle.js';

const refresh = createThrottle(10 * 60e3);
export const forgetDutyRefresh = () => refresh.reset();

export async function loadDuty(date, sh, isMgr) {
  if (date >= opDayStr() && date <= addDays(opDayStr(), 14)) {
    await refresh.run(date, async () => {
      const { error } = await supabase.rpc('apply_channel_assignments', { p_from: date, p_to: date });
      if (error) throw error;
    });
  }
  const rs = await Promise.all([
    supabase.from('duty_channels').select('*').order('sort').order('name'),
    supabase.from('duty_assignments').select('*').eq('duty_date', date).eq('shift', sh),
    supabase.from('duty_log').select('*').eq('duty_date', date).eq('shift', sh).order('at', { ascending: false }).limit(30)
  ]);
  const bad = rs.find(r => r.error);
  if (bad) throw bad.error;
  const [all, rows, log] = rs.map(r => r.data || []);
  let pool = [];
  if (isMgr) {
    const p = await supabase.rpc('duty_candidates', { p_date: date, p_shift: sh });
    if (p.error) throw p.error;
    pool = p.data || [];
  }
  return { all, channels: all.filter(x => !x.deleted), rows, log, pool };
}
