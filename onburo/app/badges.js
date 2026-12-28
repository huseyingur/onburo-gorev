'use client';
/* Menüdeki sayaçlar: atanmamış görev, izin isteği, bilgi bildirimi, onay bekleyen kayıt */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { todayStr } from '../lib/util';
import { sira } from '../lib/onay';
import { rozet } from '../lib/egitim/api';

export function useBadges({ me, isMgr, isAdmin, ver, hashPage, catList, egitimAcik = false }) {
  const [unCount, setUnCount] = useState(0);
  const [leaveCount, setLeaveCount] = useState(0);
  const [wikiCount, setWikiCount] = useState(0); // Bilgi Merkezi: çözülmemiş "yanlış / anlamadım" bildirimleri (yalnız yönetici)
  const [onayCount, setOnayCount] = useState(0);
  const [egitimCount, setEgitimCount] = useState(0); // Eğitim: personelde geciken bölüm, mentorda onay bekleyen bölüm (Yönetici / Manager için 0)

  useEffect(() => {
    if (!isMgr) return;
    // Alt maddeleri olan checklist görevlerinin ana görevi atamasızdır; onlar "atanmamış" sayılmaz
    supabase.from('tasks').select('id, category_id, task_items(id)').is('assignee', null).eq('status', 'open')
      .then(({ data }) => {
        const trace = catList.find(k => k.name === 'Trace')?.id;
        setUnCount((data || []).filter(t => !(t.task_items || []).length && !(trace && t.category_id === trace)).length);
      });
  }, [isMgr, ver, catList]);

  useEffect(() => {
    if (!isAdmin) return;
    supabase.from('leave_requests').select('id', { count: 'exact', head: true }).eq('status', 'pending').gte('date_to', todayStr())
      .then(({ count }) => setLeaveCount(count || 0));
  }, [isAdmin, ver, hashPage]);

  useEffect(() => {
    if (!isAdmin) { setWikiCount(0); return; } // eslint-disable-line react-hooks/set-state-in-effect -- yetki kalkınca sayaç sıfırlanır
    supabase.from('wiki_feedback').select('id', { count: 'exact', head: true }).is('resolved_at', null)
      .then(({ count }) => setWikiCount(count || 0));
  }, [isAdmin, ver, hashPage]);

  useEffect(() => { // yöneticinin / süpervizörün onay bekleyen kayıtları (Yönetici dışındakilerde kendi gönderdikleri hariç)
    if (!me?.active || sira(me) < 2) return;
    const q = t => {
      const r = supabase.from(t).select('id', { count: 'exact', head: true }).eq('status', 'bekliyor');
      return me.user_group === 'admin' ? r : r.neq('submitted_by', me.id);
    };
    Promise.all([q('checkin_reports'), q('kb_sessions'), q('eb_sessions')]).then(([a, b, d]) => setOnayCount((a.count || 0) + (b.count || 0) + (d.count || 0)));
  }, [me?.id, ver, hashPage]); // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (!egitimAcik) { setEgitimCount(0); return undefined; } // eslint-disable-line react-hooks/set-state-in-effect -- önizleme / yetki yok: sayaç sıfırlanır
    let live = true;
    rozet({ db: supabase }).then((n) => { if (live) setEgitimCount(Number.isInteger(n) && n > 0 ? n : 0); })
      .catch(() => { if (live) setEgitimCount(0); }); // sayaç sorulamazsa rozet gösterilmez; menü ve sayfa etkilenmez
    return () => { live = false; };
  }, [egitimAcik, ver, hashPage]);

  return { unCount, leaveCount, wikiCount, onayCount, egitimCount };
}
