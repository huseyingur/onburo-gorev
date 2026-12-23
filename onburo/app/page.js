'use client';
import { todayStr } from '../lib/util';
import { useEffect, useState, useRef, useCallback } from 'react';
import { supabase, setReadOnly } from '../lib/supabase';
import { RolesScreen, previewProfile } from './roles';
import { usePermissions, canFor } from './perms';
import { GroupsScreen } from './groups';
import { HandoverScreen } from './handover';
import { CloseScreen, DevirlerScreen } from './devir';
import { AuditScreen } from './audit';
import { UsageScreen, usePresence } from './usage';
import { sira } from '../lib/onay';
import { CheckinPage } from './checkin';
import { PlanScreen, StaffPage } from './plan';
import { SetupScreen } from './setup';
import { OpsScreen } from './ops';
import { useAnnouncements, AnnouncementsScreen, UrgentPopup } from './announce';
import { NotifyPrompt, notifyAssigned } from './notify';
import { notifyDuty } from './duty';
import { SettingsScreen } from './settings';
import { useAccountPrefs, useAutoLogout } from '../lib/prefs';
import { CashForm } from './checklist';
import { Shell, PAGES, allowed, useHashPage, kortOnly } from './shell';
import WikiScreen from './wiki';
import EgitimScreen from './egitim';
import { Modal, Loading, LoadError, Empty, Toasts, AskHost, toast, errText } from './ui';
import { goto, groupName } from './common';
import { PageHead } from './data';
import { Login } from './login';
import { GroupTasks } from './task';
import { Mine, ShiftView, Unassigned } from './views';
import { Report } from './report';
import { Manage } from './manage';
import { LeavePage, AutoPage, GenPage } from './planning';
import { DutyCard } from './duty';
import { TaskForm, CancelForm, NotesPanel, PresetForm } from './taskform';
import { Users } from './users';
import Court from './court';

/* ---------- Ana uygulama ---------- */
function Main() {
  const [session, setSession] = useState(undefined);
  const [me, setMe] = useState(null);
  const [meLoaded, setMeLoaded] = useState(false);
  const hashPage = useHashPage();
  const [people, setPeople] = useState([]);
  const [catList, setCatList] = useState([]);
  const [loadErr, setLoadErr] = useState('');
  const [ver, setVer] = useState(0);
  const [editing, setEditing] = useState(null);
  const [unCount, setUnCount] = useState(0);
  const [preview, setPreview] = useState(null); // { group, userId }

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => setSession(data.session));
    const { data: sub } = supabase.auth.onAuthStateChange((_e, s) => setSession(s));
    return () => sub.subscription.unsubscribe();
  }, []);

  const loadPeople = useCallback(async () => {
    if (!session) return;
    const [p, k] = await Promise.all([supabase.from('profiles').select('id,full_name,username,role,active,user_group').order('full_name'), supabase.from('categories').select('*').order('id')]);
    if (p.error) { setLoadErr(p.error.message); setMeLoaded(true); return; }
    setLoadErr(''); setPeople(p.data || []); const meRow = (p.data || []).find(x => x.id === session.user.id);
    setCatList((k.data || []).filter(x => !x.admin_only || meRow?.role === 'admin')); // admin_only kategoriler yalnızca Yönetici/Manager'a gösterilir
    setMe((p.data || []).find(x => x.id === session.user.id) || null);
    setMeLoaded(true);
  }, [session]);
  useEffect(() => { if (!session) { setMe(null); setMeLoaded(false); setEditing(null); setReadOnly(false); setPreview(null); return; } loadPeople(); }, [session, loadPeople]);
  useEffect(() => { setEditing(null); }, [hashPage]);

  const realAdmin = !!me && me.active && me.role === 'admin';
  const pv = preview && realAdmin ? preview : null;
  const view = pv ? previewProfile(pv, people) : me;
  const isMgr = !!view && view.active && (view.role === 'admin' || view.role === 'supervisor');
  const isAdmin = !!view && view.active && view.role === 'admin';
  const [permRows, reloadPerms] = usePermissions(me?.active ? me.id : null, ver);
  const can = canFor(permRows, view);
  usePresence(session && me?.active && !pv ? me.id : null); // kullanım takibi: önizlemede kayıt bırakılmaz
  const startPreview = p => { setReadOnly(true); setEditing(null); setPreview(p); goto('mine'); };
  const stopPreview = () => { setReadOnly(false); setEditing(null); setPreview(null); goto('roles'); };

  useEffect(() => {
    if (!isMgr) return;
    // Alt maddeleri olan checklist görevlerinin ana görevi atamasızdır; onlar "atanmamış" sayılmaz
    supabase.from('tasks').select('id, category_id, task_items(id)').is('assignee', null).eq('status', 'open')
      .then(({ data }) => setUnCount((data || []).filter(t => !(t.task_items || []).length).length));
  }, [isMgr, ver, catList]);

  // Canlı yenileme: başkasının değişikliği (görev/not) gelince ekranlar yeniden yüklenir
  useEffect(() => {
    if (!session) return;
    let timer;
    const kick = () => { clearTimeout(timer); timer = setTimeout(() => setVer(v => v + 1), 800); };
    const ch = supabase.channel('live-tasks')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'tasks' }, p => { notifyAssigned(p, session.user.id); kick(); })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'task_notes' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'task_items' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'cash_handovers' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'beo_groups' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'handover_notes' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'shift_closings' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'leave_requests' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'hotel_imports' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'duty_managers' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'hotel_events' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'hotel_vip_rules' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'duty_channels' }, kick)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'duty_assignments' }, kick)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'duty_log' }, p => { notifyDuty(p.new, session.user.id); kick(); })
      .subscribe();
    const onVis = () => { if (document.visibilityState === 'visible') kick(); };
    document.addEventListener('visibilitychange', onVis);
    const poll = setInterval(kick, 5 * 60e3); // bağlantı koparsa yedek
    return () => { clearTimeout(timer); clearInterval(poll); document.removeEventListener('visibilitychange', onVis); supabase.removeChannel(ch); };
  }, [session]);

  const [leaveCount, setLeaveCount] = useState(0);
  useEffect(() => {
    if (!isAdmin) return;
    supabase.from('leave_requests').select('id', { count: 'exact', head: true }).eq('status', 'pending').gte('date_to', todayStr())
      .then(({ count }) => setLeaveCount(count || 0));
  }, [isAdmin, ver, hashPage]);

  const [wikiCount, setWikiCount] = useState(0); // Bilgi Merkezi: çözülmemiş "yanlış / anlamadım" bildirimleri (yalnız yönetici)
  useEffect(() => {
    if (!isAdmin) { setWikiCount(0); return; }
    supabase.from('wiki_feedback').select('id', { count: 'exact', head: true }).is('resolved_at', null)
      .then(({ count }) => setWikiCount(count || 0));
  }, [isAdmin, ver, hashPage]);

  const [onayCount, setOnayCount] = useState(0);
  useEffect(() => { // yöneticinin / süpervizörün onay bekleyen kayıtları (kendi gönderdikleri hariç)
    if (!me?.active || sira(me) < 2) return;
    const q = t => supabase.from(t).select('id', { count: 'exact', head: true }).eq('status', 'bekliyor').neq('submitted_by', me.id);
    Promise.all([q('checkin_reports'), q('kb_sessions'), q('eb_sessions')]).then(([a, b, d]) => setOnayCount((a.count || 0) + (b.count || 0) + (d.count || 0)));
  }, [me?.id, ver, hashPage]); // eslint-disable-line react-hooks/exhaustive-deps

  const ann = useAnnouncements(me?.active ? me.id : null, ver);
  const account = useAccountPrefs(session === undefined ? undefined : session?.user.id || null);
  useAutoLogout(!!session, () => { signOut('local'); toast('İşlem yapılmadığı için oturum kapatıldı.'); });

  const names = Object.fromEntries(people.map(p => [p.id, p.full_name || p.username || p.email]));
  const bump = () => setVer(v => v + 1);
  // RLS yetkisiz güncellemeyi hata vermeden 0 satırla geçer; bu yüzden dönen satır kontrol edilir
  const writeTask = async (id, f) => {
    const { data, error } = await supabase.from('tasks').update(f).eq('id', id).select('id');
    if (error) { toast('Kaydedilemedi: ' + errText(error), { error: true }); return false; }
    if (!data?.length) { toast('Kaydedilemedi: bu görevi değiştirme yetkiniz yok.', { error: true }); return false; }
    return true;
  };
  const reopen = async t => {
    if (await writeTask(t.id, { status: 'open', cancel_reason: null, cancelled_at: null, cancelled_by: null, completed_at: null })) { toast('Görev yeniden açıldı.'); bump(); }
  };
  const toggle = async (t, patch) => {
    const done = t.status !== 'done';
    const f = { status: done ? 'done' : 'open', completed_at: done ? new Date().toISOString() : null };
    if (!(await writeTask(t.id, f))) return;
    patch(t.id, { ...f, completed_by: done ? session.user.id : null });
    if (done) toast('Görev tamamlandı.', { action: async () => { if (await writeTask(t.id, { status: 'open', completed_at: null })) bump(); } });
  };
  const assign = async (t, uid, patch) => {
    if (!uid || uid === t.assignee) return;
    const prev = t.assignee;
    if (!(await writeTask(t.id, { assignee: uid }))) return;
    patch(t.id, { assignee: uid, auto_assigned: false }); bump(); // elle atama "plana göre" işaretini veritabanında da siler
    toast(`Sorumlu: ${names[uid]}`, prev ? { action: () => assign({ ...t, assignee: uid }, prev, patch) } : {});
  };

  const c = { me: view, myProfile: view, preview: !!pv, isAdmin, names, catList, people, isMgr, toggle, assign, ver, bump, reopen, edit: setEditing, reloadPeople: loadPeople, can, permRows, reloadPerms, pendingAnn: pv || !can('bilgilendirmeler', 'view') ? 0 : ann.pending.length, wikiCount };

  function signOut(scope) { window.history.replaceState(null, '', window.location.pathname + window.location.search); window.dispatchEvent(new HashChangeEvent('hashchange')); supabase.auth.signOut(scope === 'local' ? { scope } : undefined); }

  if (session === undefined || (session && !meLoaded)) return <main className="centered"><div className="narrow"><Loading rows={3} /></div></main>;
  if (!session) return <Login />;
  if (!me || !me.active) return (
    <main className="centered"><div className="narrow">
      {loadErr
        ? <LoadError error={{ message: loadErr }} onRetry={loadPeople} />
        : <Empty title="Hesap etkin değil">Hesabınız henüz etkinleştirilmemiş. Lütfen yöneticiyle iletişime geçin.</Empty>}
      <button type="button" className="btn ghost block" onClick={() => signOut()}>Çıkış</button>
    </div></main>
  );

  const ok = allowed(hashPage, isMgr, isAdmin, can, view.user_group);
  const page = ok ? hashPage : kortOnly(view.user_group) ? 'kort' : 'mine';
  const close = () => setEditing(null);
  const saved = () => { setEditing(null); bump(); };
  const e = editing;
  const dialogTitle = e && { cancel: 'Görevi iptal et', notes: 'Notlar', cash: 'Kasa devri', preset: e.data.id ? 'Şablonu düzenle' : 'Yeni hızlı şablon', tpl: 'Tekrarlayan görevi düzenle', task: 'Görevi düzenle' }[e.kind];

  return (
    <>
      <Shell page={page} isMgr={isMgr} isAdmin={isAdmin} can={can} group={view.user_group} userName={view.full_name || view.username} roleName={groupName(view)} unCount={unCount} annCount={c.pendingAnn} leaveCount={leaveCount} wikiCount={wikiCount} onayCount={onayCount} onSignOut={() => signOut()}>
        {!ok && PAGES[hashPage] && !(kortOnly(view.user_group) && hashPage === 'mine') && <div className="notice is-warn" role="alert">"{PAGES[hashPage].label}" sayfasını görme yetkiniz yok.</div>}
        {pv && <div className="notice is-warn previewbar" role="status"><b>Önizleme: {groupName(view)}</b><span>{view.full_name || view.username} · salt okunur</span><button type="button" className="btn sm push" onClick={stopPreview}>Önizlemeden çık</button></div>}
        {!pv && <NotifyPrompt />}
        {page === 'mine' && <Mine key={view.id} c={c} />}
        {page === 'ops' && <OpsScreen c={c} Head={PageHead} />}
        {page === 'bilgi' && <AnnouncementsScreen c={c} ann={ann} Head={PageHead} />}
        {page === 'wiki' && <WikiScreen c={c} />}
        {page === 'egitim' && <EgitimScreen c={c} />}
        {page === 'shift' && <ShiftView c={c} />}
        {page === 'plan' && <PlanScreen c={c} Head={PageHead} />}
        {page === 'handover' && <><PageHead page="handover" sub="Bir sonraki vardiyaya bırakılan notlar" /><HandoverScreen c={c} /></>}
        {page === 'kapat' && <><PageHead page="kapat" sub="Checklist, kasa devri, devredilen işler ve notlar" /><CloseScreen c={c} /></>}
        {page === 'devirler' && <><PageHead page="devirler" sub="Kim, kime, neyi devretti" /><DevirlerScreen c={c} /></>}
        {page === 'groups' && <GroupsScreen c={c} Tasks={GroupTasks} Head={PageHead} />}
        {page === 'kort' && <Court readOnly={!!pv} />}
        {page === 'un' && <Unassigned c={c} />}
        {page === 'report' && <Report c={c} />}
        {['manage', 'presets', 'rec'].includes(page) && <Manage key={page} page={page} c={c} />}
        {page === 'duty' && <><PageHead page="duty" sub="Kanallar ve bu vardiyanın sorumluları" /><DutyCard c={c} editable /></>}
        {page === 'auto' && <AutoPage c={c} />}
        {page === 'leave' && <LeavePage c={c} />}
        {page === 'gen' && <GenPage c={c} />}
        {page === 'staffs' && <><PageHead page="staffs" sub="Plan personeli, uygulama hesabı ve işe giriş tarihi" /><StaffPage c={c} /></>}
        {page === 'setup' && <SetupScreen c={c} Head={PageHead} />}
        {page === 'users' && <Users c={c} />}
        {page === 'settings' && (pv ? <><PageHead page="settings" /><Empty title="Ayarlar kişiseldir">Bu sayfa önizlemede gösterilmez.</Empty></> : <SettingsScreen account={account} Head={PageHead} />)}
        {page === 'roles' && <RolesScreen c={c} Head={PageHead} onStart={startPreview} />}
        {page === 'audit' && <><PageHead page="audit" title="Denetim" /><AuditScreen c={c} /></>}
        {page === 'checkin' && <><PageHead page="checkin" sub="Kayıt belgesi, acenta voucher ve eksik bilgi kontrolü (PMS listesiyle)" /><CheckinPage c={c} pendingCount={onayCount} /></>}
        {page === 'usage' && <><PageHead page="usage" sub="Vardiyada kim uygulamayı kullanıyor" /><UsageScreen c={c} /></>}
      </Shell>
      {!pv && can('bilgilendirmeler', 'view') && <UrgentPopup key={me.id} c={c} ann={ann} />}
      {e && (
        <Modal key={`${e.kind}-${e.data.id || 'new'}`} title={dialogTitle} subtitle={['cancel', 'notes', 'cash'].includes(e.kind) ? e.data.title : undefined} onClose={close}>
          {e.kind === 'cancel' && <CancelForm t={e.data} c={c} onCancel={close} onDone={() => { toast('Görev iptal edildi.'); saved(); }} />}
          {e.kind === 'notes' && <NotesPanel t={e.data} c={c} />}
          {e.kind === 'cash' && <CashForm t={e.data} c={c} onCancel={close} onDone={() => { toast('Kasa devri kaydedildi.'); saved(); }} />}
          {e.kind === 'preset' && <PresetForm initial={e.data} c={c} onCancel={close} onSaved={() => { toast('Şablon kaydedildi.'); saved(); }} />}
          {(e.kind === 'task' || e.kind === 'tpl') && <TaskForm mode={e.kind === 'tpl' ? 'tpl-edit' : 'task-edit'} initial={e.data} c={c} onCancel={close} onSaved={saved} />}
        </Modal>
      )}
    </>
  );
}
export default function App() {
  return (<><Main /><AskHost /><Toasts /></>);
}
