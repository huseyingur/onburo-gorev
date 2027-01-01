'use client';
import dynamic from 'next/dynamic';
import { useEffect, useState, useCallback, useMemo } from 'react';
import { useLiveRefresh } from './live';
import { useBadges } from './badges';
import { useEgitimVar } from './egitimvar';
import { supabase, setReadOnly } from '../lib/supabase';
import { RolesScreen, previewProfile } from './roles';
import { usePermissions, canFor } from './perms';
import { GroupsScreen } from './groups';
import { HandoverScreen } from './handover';
import { CloseScreen, DevirlerScreen } from './devir';
import { OzetScreen } from './ozet';
import { UsageScreen, usePresence } from './usage';
import { OpsScreen } from './ops';
import { useAnnouncements, AnnouncementsScreen, UrgentPopup } from './announce';
import { watchErrors } from './errlog';
import { NotifyPrompt } from './notify';
import { useAccountPrefs, useAutoLogout } from '../lib/prefs';
import { CashForm } from './checklist';
import { Shell, PAGES, allowed, useHashPage, kortOnly } from './shell';
import { Modal, Loading, LoadError, Empty, Toasts, AskHost, toast, errText } from './ui';
import { goto, groupName } from './common';
import { PageHead } from './data';
import { Login } from './login';
import { GroupTasks } from './task';
import { Mine, ShiftView, Unassigned } from './views';
import { DutyCard } from './duty';
import { TaskForm, CancelForm, NotesPanel, PresetForm } from './taskform';
import Court from './court';

/* ---------- Ana uygulama ---------- */
// Nadir ve ağır ekranlar gerektiğinde indirilir
const lazy = load => dynamic(load, { loading: () => <Loading rows={3} /> });
const EgitimScreen = lazy(() => import('./egitim'));
const AuditScreen = lazy(() => import('./audit').then(m => m.AuditScreen));
const CheckinPage = lazy(() => import('./checkin').then(m => m.CheckinPage));
const PlanScreen = lazy(() => import('./plan').then(m => m.PlanScreen));
const StaffPage = lazy(() => import('./plan').then(m => m.StaffPage));
const SetupScreen = lazy(() => import('./setup').then(m => m.SetupScreen));
const SettingsScreen = lazy(() => import('./settings').then(m => m.SettingsScreen));
const WikiScreen = lazy(() => import('./wiki'));
const Report = lazy(() => import('./report').then(m => m.Report));
const Manage = lazy(() => import('./manage').then(m => m.Manage));
const LeavePage = lazy(() => import('./planning').then(m => m.LeavePage));
const AutoPage = lazy(() => import('./planning').then(m => m.AutoPage));
const GenPage = lazy(() => import('./planning').then(m => m.GenPage));
const Users = lazy(() => import('./users').then(m => m.Users));
const EnvanterPage = lazy(() => import('./envanter').then(m => m.EnvanterPage));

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
  const [preview, setPreview] = useState(null); // { group, userId }
  const [seenPage, setSeenPage] = useState(hashPage); // sayfa değişince düzenleme penceresi kapanır
  if (seenPage !== hashPage) { setSeenPage(hashPage); setEditing(null); }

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
  useEffect(() => { if (!session) { setMe(null); setMeLoaded(false); setEditing(null); setReadOnly(false); setPreview(null); return; } loadPeople(); }, [session, loadPeople]); // eslint-disable-line react-hooks/set-state-in-effect -- çıkışta oturuma ait bilgiler temizlenir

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

  useLiveRefresh(session, hashPage, () => setVer(v => v + 1));
  const { unCount, leaveCount, wikiCount, onayCount, egitimCount } = useBadges({ me, isMgr, isAdmin, ver, hashPage, catList, egitimAcik: !pv && !isAdmin && !!me?.active });
  // Eğitim menüsü: ataması veya mentorluğu olanlara; önizlemede ve Yönetici / Manager için sorulmaz. Yenileme yalnızca Eğitim sayfası açıkken.
  const egitimVarRaw = useEgitimVar({ meId: me?.active ? me.id : null, skip: !!pv || isAdmin, ver: hashPage === 'egitim' ? ver : 0 });
  const egitimVar = pv ? false : egitimVarRaw;
  const [mineOpenCount, setMineOpenCount] = useState(null); // Bugün/Tüm ekip sekmesinde vurgu için; Mine() yükleyince bildirir

  const ann = useAnnouncements(me?.active ? me.id : null, ver);
  const account = useAccountPrefs(session === undefined ? undefined : session?.user.id || null);
  useAutoLogout(!!session, () => { signOut('local'); toast('İşlem yapılmadığı için oturum kapatıldı.'); });

  const names = useMemo(() => Object.fromEntries(people.map(p => [p.id, p.full_name || p.username || p.email])), [people]);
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

  const c = { me: view, myProfile: view, preview: !!pv, isAdmin, names, catList, people, isMgr, toggle, assign, ver, bump, reopen, edit: setEditing, reloadPeople: loadPeople, can, permRows, reloadPerms, pendingAnn: pv || !can('bilgilendirmeler', 'view') ? 0 : ann.pending.length, wikiCount, setMineOpenCount };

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

  // Eğitim sayfası, menü bilgisi gelene kadar (null) açık kalır: ders sayfasında yenileme başka sayfaya atmasın
  const ok = allowed(hashPage, isMgr, isAdmin, can, view.user_group, hashPage === 'egitim' ? egitimVar !== false : egitimVar === true);
  const page = ok ? hashPage : kortOnly(view.user_group) ? 'kort' : 'mine';
  const close = () => setEditing(null);
  const saved = () => { setEditing(null); bump(); };
  const e = editing;
  const dialogTitle = e && { cancel: 'Görevi iptal et', notes: 'Notlar', cash: 'Kasa devri', preset: e.data.id ? 'Şablonu düzenle' : 'Yeni hızlı şablon', tpl: 'Tekrarlayan görevi düzenle', task: 'Görevi düzenle' }[e.kind];

  return (
    <>
      <Shell page={page} isMgr={isMgr} isAdmin={isAdmin} can={can} group={view.user_group} egitimVar={egitimVar === true} userName={view.full_name || view.username} roleName={groupName(view)} unCount={unCount} annCount={c.pendingAnn} leaveCount={leaveCount} wikiCount={wikiCount} onayCount={onayCount} egitimCount={egitimVar === true ? egitimCount : 0} mineOpenCount={mineOpenCount} onSignOut={() => signOut()}>
        {!ok && PAGES[hashPage] && !(kortOnly(view.user_group) && hashPage === 'mine') && <div className="notice is-warn" role="alert">"{PAGES[hashPage].label}" sayfasını görme yetkiniz yok.</div>}
        {pv && <div className="notice is-warn previewbar" role="status"><b>Önizleme: {groupName(view)}</b><span>{view.full_name || view.username} · salt okunur</span><button type="button" className="btn sm push" onClick={stopPreview}>Önizlemeden çık</button></div>}
        {!pv && <NotifyPrompt />}
        {page === 'mine' && <Mine key={view.id} c={c} />}
        {page === 'ops' && <OpsScreen c={c} Head={PageHead} />}
        {page === 'envanter' && <><PageHead page="envanter" sub="Haftalık depo sayımı" /><EnvanterPage c={c} /></>}
        {page === 'bilgi' && <AnnouncementsScreen c={c} ann={ann} Head={PageHead} />}
        {page === 'wiki' && <WikiScreen c={c} />}
        {page === 'egitim' && <EgitimScreen c={c} />}
        {page === 'shift' && <ShiftView c={c} />}
        {page === 'plan' && <PlanScreen c={c} Head={PageHead} />}
        {page === 'handover' && <><PageHead page="handover" sub="Vardiya boyunca yazılan notlar" /><HandoverScreen c={c} /></>}
        {page === 'kapat' && <><PageHead page="kapat" sub="Checklist, kasa devri, devredilen işler ve notlar" /><CloseScreen c={c} /></>}
        {page === 'ozet' && <><PageHead page="ozet" sub="Kapatılan vardiyada kim ne yaptı" /><OzetScreen c={c} /></>}
        {page === 'devirler' && <><PageHead page="devirler" sub="Kim, kime, neyi devretti" /><DevirlerScreen c={c} /></>}
        {page === 'groups' && <GroupsScreen c={c} Tasks={GroupTasks} Head={PageHead} />}
        {page === 'kort' && <Court readOnly={!!pv} />}
        {page === 'un' && <Unassigned c={c} />}
        {page === 'report' && <Report c={c} />}
        {['manage', 'presets', 'rec'].includes(page) && <Manage key={page} page={page} c={c} />}
        {page === 'duty' && <><PageHead page="duty" sub="Kanallar ve bu vardiyanın sorumluları" /><DutyCard c={c} editable /></>}
        {page === 'auto' && <AutoPage c={c} />}
        {page === 'leave' && <LeavePage c={c} />}
        {page === 'leaveadmin' && <LeavePage c={c} />}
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
  useEffect(() => watchErrors(), []);
  return (<><Main /><AskHost /><Toasts /></>);
}
