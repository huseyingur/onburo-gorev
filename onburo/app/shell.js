'use client';
/* Uygulama kabuğu: masaüstünde sol menü; tablet ve telefonda üst başlık + alt sekme çubuğu. */
import { useEffect, useState } from 'react';
import { Icon, Modal } from './ui';
import { pageVisible } from './perms';
import { nowShift } from './handover';
import { SHIFT_NAME } from './common';

// Sayfa listesi tek yerde: ad, kısa ad (alt çubuk), bölüm ve gereken yetki
export const PAGES = {
  mine: { label: 'Görev Merkezim', short: 'Görevler', group: 'Günlük' },
  ops: { label: 'Operasyon Merkezi', short: 'Operasyon', group: 'Günlük' },
  bilgi: { label: 'Duyuru Merkezi', short: 'Duyuru', group: 'Günlük' },
  shift: { label: 'Vardiya Görevleri', short: 'Vardiya', group: 'Günlük' },
  plan: { label: 'Shift', short: 'Shift', group: 'Günlük' },
  handover: { label: 'Vardiya Devir Kayıtları', short: 'Devir', group: 'Günlük' },
  request: { label: 'Misafir Talep ve Takip', short: 'Talepler', group: 'Günlük' },
  groups: { label: 'Grup Operasyonları', short: 'Gruplar', group: 'Günlük' },
  checkin: { label: 'Check-in Kontrol', short: 'Check-in', group: 'Günlük' },
  kort: { label: 'Kort Rezervasyon', short: 'Kort', group: 'Günlük', need: 'kort' },
  staffs: { label: 'Personel listesi', group: 'Personel yönetimi', need: 'mgr' },
  autoassign: { label: 'Otomatik atama ayarları', group: 'Personel yönetimi', need: 'mgr' },
  leaves: { label: 'İzin istekleri', group: 'Personel yönetimi', need: 'mgr' },
  autoplan: { label: 'Otomatik planlama', group: 'Personel yönetimi', need: 'mgr' },
  report: { label: 'Personel raporu', group: 'Personel yönetimi', need: 'mgr' },
  manage: { label: 'Görev ekle', group: 'Planlama', need: 'mgr' },
  un: { label: 'Atanmamış', group: 'Planlama', need: 'mgr' },
  setup: { label: 'Weekly Setup', group: 'Planlama', need: 'admin' },
  users: { label: 'Kullanıcılar', group: 'Sistem', need: 'admin' },
  audit: { label: 'Denetim', group: 'Sistem', need: 'mgr' },
  usage: { label: 'Kullanım takibi', group: 'Sistem', need: 'mgr' },
  roles: { label: 'Rol yetkileri', group: 'Sistem', need: 'admin' },
  settings: { label: 'Ayarlarım', group: 'Sistem' },
};
const BOTTOM = ['mine', 'bilgi', 'shift', 'handover', 'request'];
// Kort Rezervasyon yalnızca bu gruplara açıktır (asıl güvenlik veritabanındaki court_can() / court_admin() fonksiyonlarındadır)
export const KORT_GROUPS = ['rezidans', 'supervisor', 'manager', 'admin'];
export const allowed = (key, isMgr, isAdmin, can, group) => {
  const p = PAGES[key];
  if (!p) return false;
  if (p.need === 'kort') { if (!KORT_GROUPS.includes(group)) return false; }
  else if (p.need && !(p.need === 'mgr' ? isMgr : isAdmin)) return false;
  return pageVisible(key, can);
};

/* Açık sayfa adres çubuğunda (#shift gibi) tutulur: yenileme ve geri tuşu aynı sayfaya döner */
export function useHashPage() {
  const read = () => (typeof window === 'undefined' ? '' : window.location.hash.slice(1));
  const [page, setPage] = useState(() => read() || 'mine');
  useEffect(() => {
    const on = () => { setPage(read() || 'mine'); window.scrollTo(0, 0); };
    window.addEventListener('hashchange', on);
    return () => window.removeEventListener('hashchange', on);
  }, []);
  return page;
}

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

export function Shell({ page, isMgr, isAdmin, can, group, userName, roleName, unCount, annCount, onSignOut, children }) {
  const [menu, setMenu] = useState(false);
  const shift = useNowShift();
  const now = <div className="shnow" data-shift={shift}><i className="shbadge" aria-hidden="true">{shift}</i>{SHIFT_NAME(shift)}</div>;
  useEffect(() => { setMenu(false); }, [page]);
  useEffect(() => { document.title = `${PAGES[page].label} · Önbüro Görevler`; }, [page]);

  const keys = Object.keys(PAGES).filter(k => allowed(k, isMgr, isAdmin, can, group));
  const tabs = BOTTOM.filter(k => keys.includes(k));
  const link = (k, short) => (
    <a key={k} href={`#${k}`} className="navlink" aria-current={page === k ? 'page' : undefined} onClick={() => setMenu(false)}>
      <Icon name={k === 'kort' ? 'plan' : k} />{/* kort için ayrı ikon eklenene kadar 'plan' ikonu */}
      <span>{short ? PAGES[k].short : PAGES[k].label}</span>
      {k === 'un' && unCount > 0 && <span className="count" aria-label={`${unCount} atanmamış görev`}>{unCount}</span>}
      {k === 'bilgi' && annCount > 0 && <span className="count is-alert" role="img" aria-label={`${annCount} duyuru onay bekliyor`}>!</span>}
    </a>
  );
  const sections = [...new Set(keys.map(k => PAGES[k].group))].map(g => (
    <div key={g} className="navgroup">
      <div className="navtitle">{g}</div>
      {keys.filter(k => PAGES[k].group === g).map(k => link(k))}
    </div>
  ));
  const user = (
    <div className="userbox">
      <a href="#settings" className="userlink" onClick={() => setMenu(false)}><b>{userName}</b><span>{roleName}</span></a>
      <button type="button" className="btn ghost sm" onClick={onSignOut}><Icon name="out" size={16} />Çıkış</button>
    </div>
  );

  return (
    <div className="shell">
      <a className="skip" href="#icerik" onClick={e => { e.preventDefault(); document.getElementById('icerik').focus(); }}>İçeriğe geç</a>
      <aside className="sidebar">
        <div className="brand"><span className="logo" aria-hidden="true">GS</span><div><b>Grand Sapphire</b><span>Önbüro Görevler</span>{now}</div></div>
        <nav aria-label="Ana menü">{sections}</nav>
        {user}
      </aside>
      <header className="topbar">
        <span className="logo" aria-hidden="true">GS</span>
        <div><b>Grand Sapphire</b><span>{userName}</span>{now}</div>
      </header>
      <main id="icerik" tabIndex={-1}>{children}</main>
      <nav className="bottombar" aria-label="Hızlı menü" style={{ '--tabs': tabs.length + 1 }}>
        {tabs.map(k => link(k, true))}
        <button type="button" className="navlink" aria-haspopup="dialog" aria-current={BOTTOM.includes(page) ? undefined : 'page'} onClick={() => setMenu(true)}>
          <Icon name="menu" /><span>Menü</span>
          {isMgr && unCount > 0 && <span className="count" aria-hidden="true">{unCount}</span>}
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
