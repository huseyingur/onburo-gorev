'use client';
/* Canlı yenileme: başkasının değişikliği (görev / not) gelince açık ekran yeniden yüklenir.
   Sekme arka plandayken yüklenmez; geri dönüldüğünde bir kez yenilenir. */
import { useEffect, useLayoutEffect, useRef } from 'react';
import { supabase } from '../lib/supabase';
import { LIVE_TABLES, relevant } from '../lib/live';
import { notifyAssigned } from './notify';
import { notifyDuty } from './duty';
import { forgetDutyRefresh } from '../lib/duty/api';

export function useLiveRefresh(session, page, bump) {
  const pageRef = useRef(page); useLayoutEffect(() => { pageRef.current = page; });
  useEffect(() => {
    if (!session) return;
    let timer;
    const kick = () => { clearTimeout(timer); timer = setTimeout(() => { if (document.visibilityState === 'visible') bump(); }, 800); };
    const changed = table => () => {
      if (table === 'duty_channels' || table === 'leave_requests') forgetDutyRefresh();
      if (relevant(table, pageRef.current)) kick();
    };
    const all = supabase.channel('live-tasks')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'tasks' }, p => { notifyAssigned(p, session.user.id); kick(); })
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'duty_log' }, p => { notifyDuty(p.new, session.user.id); kick(); });
    const ch = LIVE_TABLES.reduce((c, table) => c.on('postgres_changes', { event: '*', schema: 'public', table }, changed(table)), all).subscribe();
    const onVis = () => { if (document.visibilityState === 'visible') kick(); };
    document.addEventListener('visibilitychange', onVis);
    const poll = setInterval(kick, 5 * 60e3); // bağlantı koparsa yedek
    return () => { clearTimeout(timer); clearInterval(poll); document.removeEventListener('visibilitychange', onVis); supabase.removeChannel(ch); };
  }, [session]); // eslint-disable-line react-hooks/exhaustive-deps
}
