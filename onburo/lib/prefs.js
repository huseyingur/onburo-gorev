'use client';
import { useCallback, useEffect, useState } from 'react';
import { supabase } from './supabase';

/* Hesaba bağlı ayarlar (user_prefs tablosu) her cihazda aynıdır; cihaz ayarları yalnızca bu tarayıcıda tutulur. */
export const ACCOUNT = { theme: 'system', bg: 'default', font: 'normal', start_page: 'mine' };
export const DEVICE = { notify: true, sound: true, logoutMin: 0 };

const read = (k, d) => { try { return { ...d, ...JSON.parse(localStorage.getItem(k) || '{}') }; } catch { return { ...d }; } };
const write = (k, v) => { try { localStorage.setItem(k, JSON.stringify(v)); } catch {} };
const drop = k => { try { localStorage.removeItem(k); } catch {} };

export const devicePrefs = () => read('device-prefs', DEVICE);
export function useDevicePrefs() {
  const [p, setP] = useState(devicePrefs);
  useEffect(() => {
    const on = e => setP(e.detail);
    window.addEventListener('device-prefs', on);
    return () => window.removeEventListener('device-prefs', on);
  }, []);
  const save = f => { const next = { ...devicePrefs(), ...f }; write('device-prefs', next); window.dispatchEvent(new CustomEvent('device-prefs', { detail: next })); };
  return [p, save];
}

function applyLook({ theme, bg, font }) {
  const d = document.documentElement.dataset;
  if (theme === 'system') delete d.theme; else d.theme = theme;
  d.bg = bg; d.font = font;
}

/* userId: undefined = oturum henüz bilinmiyor, null = giriş ekranı */
export function useAccountPrefs(userId) {
  const [state, setState] = useState({ prefs: ACCOUNT, user: null, error: null });
  useEffect(() => { applyLook(read('look', ACCOUNT)); }, []); // sayfa yenilenince son görünüm hemen uygulanır
  useEffect(() => {
    if (userId === undefined) return;
    if (!userId) { drop('look'); drop('last-activity'); applyLook(ACCOUNT); setState({ prefs: ACCOUNT, user: null, error: null }); return; } // eslint-disable-line react-hooks/set-state-in-effect -- çıkışta görünüm varsayılana döner
    let live = true;
    supabase.from('user_prefs').select('theme,bg,font,start_page').eq('user_id', userId).maybeSingle().then(({ data, error }) => {
      if (!live) return;
      const prefs = { ...ACCOUNT, ...(data || {}) };
      if (!error) { applyLook(prefs); write('look', prefs); }
      setState({ prefs, user: userId, error });
    });
    return () => { live = false; };
  }, [userId]);
  // Açılış sayfası: yalnızca adreste sayfa yokken (yeni giriş) uygulanır
  useEffect(() => {
    if (state.user && state.prefs.start_page !== 'mine' && !window.location.hash) window.location.hash = state.prefs.start_page;
  }, [state.user]); // eslint-disable-line react-hooks/exhaustive-deps
  const save = useCallback(async f => {
    const prev = state.prefs, next = { ...prev, ...f };
    setState(s => ({ ...s, prefs: next })); applyLook(next); write('look', next);
    const { error } = await supabase.from('user_prefs').upsert({ user_id: userId, ...next });
    if (error) { setState(s => ({ ...s, prefs: prev })); applyLook(prev); write('look', prev); }
    return error;
  }, [state.prefs, userId]);
  return { prefs: state.prefs, loaded: state.user === userId, error: state.error, save };
}

/* İşlemsizlik süresi dolunca bu cihazdan çıkış. Süre tüm sekmelerde ortaktır; tarayıcı kapalı geçen süre de sayılır. */
export function useAutoLogout(active, onTimeout) {
  const [{ logoutMin }] = useDevicePrefs();
  useEffect(() => {
    if (!active || !logoutMin) return;
    let done = false, last = 0;
    const stored = () => { try { return Number(localStorage.getItem('last-activity')) || 0; } catch { return 0; } };
    const mark = () => { const now = Date.now(); if (now - last > 5000) { last = now; write('last-activity', now); } };
    const check = () => {
      const t = Math.max(stored(), last);
      if (!done && t && Date.now() - t > logoutMin * 60e3) { done = true; onTimeout(); return true; }
      return false;
    };
    if (!check()) mark();
    const act = () => { if (!check() && !done) mark(); };
    const events = ['pointerdown', 'keydown', 'wheel', 'touchstart'];
    events.forEach(e => window.addEventListener(e, act, { passive: true }));
    document.addEventListener('visibilitychange', check);
    const timer = setInterval(check, 20e3);
    return () => { events.forEach(e => window.removeEventListener(e, act)); document.removeEventListener('visibilitychange', check); clearInterval(timer); };
  }, [active, logoutMin]); // eslint-disable-line react-hooks/exhaustive-deps
}
