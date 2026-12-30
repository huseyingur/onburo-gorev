'use client';
/* Uygulama kabuğu: masaüstünde sol menü; tablet ve telefonda üst başlık + alt sekme çubuğu. */
import { useEffect, useState } from 'react';
import { Icon, Modal } from './ui';
import { pageVisible } from './perms';
import { nowShift } from './handover';
import { teamOf } from '../lib/util';
import { SHIFT_NAME } from './common';
import { splitHash } from '../lib/hash';
import { navBlocks, familyOf, membersOf, menuKeys } from '../lib/nav';
import { rozetEtiketi } from '../lib/egitim/rapor';

// Sayfa listesi tek yerde: ad, kısa ad (alt çubuk), bölüm ve gereken yetki
export const PAGES = {
  // Sıra menü sırasıdır; yakın sayfalar menüde tek öğe olur (lib/nav.js FAMILIES)
  mine: { label: 'Bugün', short: 'Bugün', group: 'Bugün' },
  shift: { label: 'Vardiya Görevleri', short: 'Vardiya', group: 'Bugün' },
  ops: { label: 'Haftalık Durum', short: 'Haftalık', group: 'Operasyon' },
  groups: { label: 'Gruplar', short: 'Gruplar', group: 'Operasyon' },
  bilgi: { label: 'Duyuru Merkezi', short: 'Duyuru', group: 'Operasyon' },
  envanter: { label: 'Envanter', short: 'Envanter', group: 'Operasyon', need: 'envanter' }, // MODULES'te yok: Rol yetkilerinden kapatılmaz; kurallar v86 RLS'te
  kort: { label: 'Kort Rezervasyon', short: 'Kort', group: 'Kort Rezervasyon', need: 'kort' },
  handover: { label: 'Vardiya Notları', short: 'Notlar', group: 'Vardiya' },
  kapat: { label: 'Vardiyayı Kapat', short: 'Devir', group: 'Vardiya' },
  ozet: { label: 'Vardiya Özeti', short: 'Özet', group: 'Vardiya', need: 'resepsiyon' },
  checkin: { label: 'Vardiya Kontrolleri', short: 'Kontroller', group: 'Vardiya' },
  devirler: { label: 'Vardiya Kayıtları', group: 'Vardiya' },
  egitim: { label: 'Eğitim', short: 'Eğitim', group: 'Akademi', need: 'egitim' }, // Yönetici, Manager, ataması veya mentorluğu olan (egitimVar); MODULES'te yok
  wiki: { label: 'Bilgi Merkezi', short: 'Bilgi', group: 'Akademi' }, // MODULES'te yok: Rol yetkileri ekranında görünmez, kapatılamaz
  manage: { label: 'Yeni görev ekle', group: 'Görev Yönetimi', need: 'mgr' },
  presets: { label: 'Hızlı şablonlar', group: 'Görev Yönetimi', need: 'mgr' },
  rec: { label: 'Tekrarlayan görevler', group: 'Görev Yönetimi', need: 'mgr' },
  duty: { label: 'İletişim sorumluları', group: 'Görev Yönetimi', need: 'mgr' },
  un: { label: 'Atanmamış', group: 'Görev Yönetimi', need: 'mgr' },
  auto: { label: 'Görev atama sistemi', group: 'Görev Yönetimi', need: 'mgr' },
  staffs: { label: 'Personel listesi', group: 'Personel Yönetimi', need: 'mgr' },
  leaveadmin: { label: 'İzin Talepleri', short: 'İzin', group: 'Personel Yönetimi', need: 'mgr' },
  gen: { label: 'Plan oluştur', group: 'Personel Yönetimi', need: 'mgr' },
  report: { label: 'Personel raporu', group: 'Personel Yönetimi', need: 'mgr' },
  plan: { label: 'Çalışma Planım', short: 'Planım', group: 'Hesabım' },
  leave: { label: 'İzin İsteklerim', short: 'İzin', group: 'Hesabım' },
  settings: { label: 'Ayarlarım', group: 'Hesabım' },
  setup: { label: 'Haftalık Operasyon Kurulum', group: 'Sistem', need: 'admin' },
  users: { label: 'Kullanıcılar', group: 'Sistem', need: 'admin' },
  audit: { label: 'Denetim', group: 'Sistem', need: 'mgr' },
  usage: { label: 'Kullanım takibi', group: 'Sistem', need: 'mgr' },
  roles: { label: 'Rol yetkileri', group: 'Sistem', need: 'admin' },
};
const ICONS = { kapat: 'handover', ozet: 'audit', devirler: 'audit', kort: 'plan', presets: 'manage', rec: 'manage', duty: 'users', auto: 'settings', leave: 'plan', leaveadmin: 'plan', gen: 'plan', staffs: 'users' };
const BOTTOM = ['mine', 'handover', 'plan', 'bilgi'];
// Kort Rezervasyon yalnızca bu gruplara açıktır (asıl güvenlik veritabanındaki court_can() / court_admin() fonksiyonlarındadır)
export const KORT_GROUPS = ['rezidans', 'santralist', 'supervisor', 'shift_leader', 'manager', 'admin', 'kort'];
// Kort grubu yalnızca Kort Rezervasyon ve Ayarlarım sayfalarını görür (ana sayfa dahil her şey kapalı)
export const kortOnly = group => group === 'kort';
export const allowed = (key, isMgr, isAdmin, can, group, egitimVar = false) => {
  const p = PAGES[key];
  if (!p) return false;
  if (kortOnly(group)) return key === 'kort' || key === 'settings';
  if (p.need === 'kort') { if (!KORT_GROUPS.includes(group)) return false; }
  else if (p.need === 'envanter') { if (group === 'gr' || (!isMgr && !teamOf(group))) return false; } // kort yukarıda elendi
  else if (p.need === 'egitim') { if (!(isAdmin || egitimVar)) return false; }
  else if (p.need === 'resepsiyon') { if (!isMgr && ['rezidans', 'bellboy_buggy'].includes(teamOf(group))) return false; }
  else if (p.need && !(p.need === 'mgr' ? isMgr : isAdmin)) return false;
  return pageVisible(key, can);
};

/* Açık sayfa adres çubuğunda (#shift, #wiki/acil gibi) tutulur: yenileme ve geri tuşu aynı sayfaya döner.
   Ham adresi tek kanca dinler; sayfa anahtarı (useHashPage) ve alt adres (useHashRest) ondan türer. */
export function useHash(scroll = false) {
  const read = () => (typeof window === 'undefined' ? '' : window.location.hash.slice(1));
  const [hash, setHash] = useState(read);
  useEffect(() => {
    const on = () => { setHash(read()); if (scroll) window.scrollTo(0, 0); };
    window.addEventListener('hashchange', on);
    return () => window.removeEventListener('hashchange', on);
  }, [scroll]);
  return hash;
}
export function useHashPage() { return splitHash(useHash(true)).key || 'mine'; }
export function useHashRest() { return splitHash(useHash()).rest; }

/* Anlık vardiya (Kıbrıs saati): <html data-shift> ile CSS'e taşınır; sekme açık kalırsa dakikada bir yenilenir */
function useNowShift() {
  const [shift, setShift] = useState(nowShift);
  useEffect(() => {
    const id = setInterval(() => setShift(nowShift()), 60000);
    return () => clearInterval(id);
  }, []);
  useEffect(() => { document.documentElement.dataset.shift = shift; }, [shift]);
  return shift;
}

/* Sol menü açık/kapalı tercihi bu tarayıcıda hatırlanır */
function useSidebarCollapsed() {
  const [collapsed, setCollapsed] = useState(false);
  useEffect(() => {
    try { setCollapsed(localStorage.getItem('sidebarCollapsed') === '1'); } catch { /* yoksay */ } // eslint-disable-line react-hooks/set-state-in-effect -- tarayıcı tercihi açılıştan sonra okunur (sunucuda localStorage yok)
  }, []);
  const toggle = () => setCollapsed(v => {
    const next = !v;
    try { localStorage.setItem('sidebarCollapsed', next ? '1' : '0'); } catch { /* yoksay */ }
    return next;
  });
  return [collapsed, toggle];
}

/* Menü grupları (Günlük, Görevler, Personel yönetimi…) ayrı ayrı açık/kapalı tutulur; açık sayfanın grubu her zaman açık kalır */
const GROUP_KEY = 'navGroupsClosed';
function useGroupState(activeGroup) {
  const [closed, setClosed] = useState(() => new Set());
  useEffect(() => {
    try { setClosed(new Set(JSON.parse(localStorage.getItem(GROUP_KEY) || '[]'))); } catch { /* yoksay */ } // eslint-disable-line react-hooks/set-state-in-effect -- tarayıcı tercihi açılıştan sonra okunur (sunucuda localStorage yok)
  }, []);
  const toggle = g => setClosed(prev => {
    const next = new Set(prev);
    if (next.has(g)) next.delete(g); else next.add(g);
    try { localStorage.setItem(GROUP_KEY, JSON.stringify([...next])); } catch { /* yoksay */ }
    return next;
  });
  const isClosed = g => g !== activeGroup && closed.has(g);
  return [isClosed, toggle];
}

export function Shell({ page, isMgr, isAdmin, can, group, egitimVar, userName, roleName, unCount, annCount, leaveCount, wikiCount, onayCount, egitimCount = 0, mineOpenCount, onSignOut, children }) {
  const [menu, setMenu] = useState(false);
  const [seenPage, setSeenPage] = useState(page); // sayfa değişince menü kapanır
  if (seenPage !== page) { setSeenPage(page); setMenu(false); }
  const [collapsed, toggleCollapsed] = useSidebarCollapsed();
  const [isGroupClosed, toggleGroup] = useGroupState(PAGES[page]?.group);
  const shift = useNowShift();
  const now = <div className="shnow" data-shift={shift}><i className="shbadge" aria-hidden="true">{shift}</i>{SHIFT_NAME(shift)}</div>;
  useEffect(() => { document.title = `${PAGES[page].label} · Önbüro Görevler`; }, [page]);

  const keys = Object.keys(PAGES).filter(k => allowed(k, isMgr, isAdmin, can, group, egitimVar));
  const menu1 = menuKeys(keys);
  const head = k => membersOf(k, keys)[0]; // bu sayfanın menüdeki öğesi
  const tabs = [...new Set(BOTTOM.map(head).filter(k => menu1.includes(k)))];
  const here = head(page);
  const badges = k => (<>
    {k === 'un' && unCount > 0 && <span className="count" aria-label={`${unCount} atanmamış görev`}>{unCount}</span>}
    {k === 'leave' && leaveCount > 0 && <span className="count" aria-label={`${leaveCount} izin isteği bekliyor`}>{leaveCount}</span>}
    {k === 'wiki' && wikiCount > 0 && <span className="count" aria-label={`${wikiCount} açık bilgi bildirimi`}>{wikiCount}</span>}
    {k === 'checkin' && onayCount > 0 && <span className="count is-alert" aria-label={`${onayCount} kayıt onay bekliyor`}>{onayCount}</span>}
    {k === 'egitim' && egitimCount > 0 && <span className="count is-alert" aria-label={rozetEtiketi(egitimCount)}>{egitimCount}</span>}
    {k === 'bilgi' && annCount > 0 && <span className="count is-alert" role="img" aria-label={`${annCount} duyuru onay bekliyor`}>!</span>}
  </>);
  const link = (k, short) => {
    const f = familyOf(k); const members = membersOf(k, keys);
    const label = f && members.length > 1 ? (short ? f.short : f.label) : short ? PAGES[k].short : PAGES[k].label;
    return (
      <a key={k} href={`#${k}`} className="navlink" aria-current={here === k ? 'page' : undefined} onClick={() => setMenu(false)} title={label}>
        <Icon name={ICONS[k] || k} />
        <span>{label}</span>
        {members.map(m => <span key={m} className="badgeslot">{badges(m)}</span>)}
      </a>
    );
  };
  const family = familyOf(page); const siblings = membersOf(page, keys);
  const waiting = (isMgr ? unCount : 0) + leaveCount + wikiCount + onayCount + egitimCount; // menü düğmesindeki toplam
  const sections = [...new Set(keys.map(k => PAGES[k].group))].map(g => {
    const items = navBlocks(menu1, PAGES, g).map((b, i) => b.sub
      ? <div key={i} className="navsub" role="group" aria-label={b.sub}><span className="navsub-title">{b.sub}</span>{b.keys.map(k => link(k))}</div>
      : b.keys.map(k => link(k)));
    if (g === 'Bugün') return <div key={g} className="navgroup navgroup-bare">{items}</div>; // başlıksız: tek öğenin adı zaten grup adıyla aynı
    const shut = isGroupClosed(g);
    return (
      <div key={g} className="navgroup">
        <button type="button" className="navtitle" aria-expanded={!shut} onClick={() => toggleGroup(g)}>
          <span>{g}</span>
          <Icon name={shut ? 'right' : 'down'} size={14} />
        </button>
        <div className={`navgroup-items${shut ? ' is-shut' : ''}`}>
          {items}
        </div>
      </div>
    );
  });
  const user = (
    <div className="userbox">
      <a href="#settings" className="userlink" onClick={() => setMenu(false)}><b>{userName}</b><span>{roleName}</span></a>
      <button type="button" className="btn ghost sm" onClick={onSignOut} title="Çıkış"><Icon name="out" size={16} /><span className="btn-label">Çıkış</span></button>
    </div>
  );

  return (
    <div className="shell" style={{ '--side-w': collapsed ? '72px' : '232px' }}>
      <a className="skip" href="#icerik" onClick={e => { e.preventDefault(); document.getElementById('icerik').focus(); }}>İçeriğe geç</a>
      <aside className={`sidebar${collapsed ? ' is-collapsed' : ''}`}>
        <div className="brand">
          <span className="logo" aria-hidden="true">GS</span>
          {!collapsed && <div><b>Grand Sapphire</b><span>Önbüro Görevler</span>{now}</div>}
        </div>
        <button type="button" className="sidebar-toggle" onClick={toggleCollapsed} aria-label={collapsed ? 'Menüyü genişlet' : 'Menüyü daralt'} title={collapsed ? 'Menüyü genişlet' : 'Menüyü daralt'}>
          <Icon name={collapsed ? 'right' : 'left'} size={16} />
        </button>
        <nav aria-label="Ana menü">{sections}</nav>
        {user}
      </aside>
      <header className="topbar">
        <span className="logo" aria-hidden="true">GS</span>
        <div><b>Grand Sapphire</b><span>{userName}</span>{now}</div>
        {!kortOnly(group) && (
          <nav className="tbact" aria-label="Bilgi Merkezi">
            <a href="#wiki" className="btn ghost">Bilgi</a>
          </nav>
        )}
      </header>
      <main id="icerik" tabIndex={-1}>
        {family && siblings.length > 1 && (
          <nav className="pagetabs" aria-label={family.label}>
            {siblings.map(k => (
              <a key={k} href={`#${k}`} aria-current={page === k ? 'page' : undefined}
                className={family.label === 'Bugün' && k !== 'mine' && mineOpenCount === 0 ? 'is-highlight' : undefined}>
                {family.tabs[k]}
              </a>
            ))}
          </nav>
        )}
        {children}
      </main>
      <nav className="bottombar" aria-label="Hızlı menü" style={{ '--tabs': tabs.length + 1 }}>
        {tabs.map(k => link(k, true))}
        <button type="button" className="navlink" aria-haspopup="dialog" aria-current={tabs.includes(here) ? undefined : 'page'} onClick={() => setMenu(true)}>
          <Icon name="menu" /><span>Menü</span>
          {waiting > 0 && <span className="count" aria-label={`${waiting} bekleyen iş`}>{waiting}</span>}
        </button>
      </nav>
      {menu && (
        <Modal title="Menü" onClose={() => setMenu(false)} size="sm">
          <nav className="sheetnav" aria-label="Tüm sayfalar">{sections}</nav>
          {user}
        </Modal>
      )}
    </div>
  );
}
