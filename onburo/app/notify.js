'use client';
import { useState } from 'react';
import { toast } from './ui';
import { devicePrefs } from '../lib/prefs';

/* Tarayıcı bildirimi: yalnızca uygulama (sekme) açıkken çalışır; kapalı tarayıcıya bildirim gönderilmez. */
const supported = () => typeof window !== 'undefined' && 'Notification' in window;
const store = { get: k => { try { return localStorage.getItem(k); } catch { return null; } }, set: (k, v) => { try { localStorage.setItem(k, v); } catch {} } };

// Vardiya planına göre toplu atamada her görev için ayrı bildirim yerine kısa bir beklemeden sonra tek özet bildirimi gösterilir.
const autoQueue = new Map();
let autoTimer = null;
function queueAuto(n) {
  autoQueue.set(n.id, n.title);
  clearTimeout(autoTimer);
  autoTimer = setTimeout(() => {
    const titles = [...autoQueue.values()];
    autoQueue.clear();
    autoTimer = null;
    if (!titles.length) return;
    sysNotify('Shift planına göre size görev atandı', titles.length === 1 ? titles[0] : `${titles.length} yeni görev`, 'auto-assign', 'mine');
  }, 2500);
}

// Canlı değişiklik (tasks) bana yeni atanmış bir görevse bildir. Şablon/grup tarafından üretilen günlük görevler bildirilmez.
export function notifyAssigned(p, meId) {
  const n = p.new, o = p.old;
  if (n && n.assignee !== meId) autoQueue.delete(n.id); // özet beklerken başkasına geçtiyse özetten çıkar
  if (!n || !meId || n.assignee !== meId || n.status !== 'open') return;
  if (p.eventType === 'INSERT') { if (n.template_id || n.group_id || n.created_by === meId) return; }
  else if (p.eventType === 'UPDATE') { if (!o || o.assignee === n.assignee) return; }
  else return;
  if (n.auto_assigned) { queueAuto(n); return; }
  sysNotify('Size yeni görev atandı', n.title, n.id, 'mine');
}

// Yeni misafir talebi: shift leader ve üzerine
export function notifyGuest(p, meId, { cat, boss, lead }) {
  const n = p.new;
  if (p.eventType !== 'INSERT' || !n || !cat || n.category_id !== cat || n.created_by === meId || !(boss || lead)) return;
  sysNotify('Yeni misafir talebi', n.title, n.id, 'shift');
}

// Tarayıcılar sesi ancak kullanıcı sayfaya bir kez dokunduktan sonra çalar
let audio = null;
if (typeof window !== 'undefined') window.addEventListener('pointerdown', () => {
  try { audio ||= new (window.AudioContext || window.webkitAudioContext)(); audio.resume(); } catch {}
});
function beep() {
  if (!audio) return;
  try {
    const o = audio.createOscillator(), g = audio.createGain(), t = audio.currentTime;
    o.frequency.value = 880; g.gain.setValueAtTime(0.15, t); g.gain.exponentialRampToValueAtTime(0.001, t + 0.35);
    o.connect(g).connect(audio.destination); o.start(t); o.stop(t + 0.35);
  } catch {}
}

/* Tarayıcı bildirimi; izin yoksa veya tarayıcı desteklemiyorsa (bazı telefonlar) uygulama içi bildirim */
export function sysNotify(title, body, tag, page) {
  const open = () => { window.focus(); window.location.hash = page; };
  const prefs = devicePrefs();
  if (!prefs.notify && page !== 'bilgi') return; // bilgilendirme hatırlatmaları her zaman gösterilir
  if (prefs.sound) beep();
  if (supported() && Notification.permission === 'granted') {
    try {
      const note = new Notification(title, { body, tag, renotify: true, silent: !prefs.sound || !!audio }); // renotify: aynı etiketli hatırlatma yeniden uyarır
      note.onclick = () => { open(); note.close(); };
      return;
    } catch {}
  }
  toast(`${title}: ${body}`, { action: open, actionLabel: 'Aç' });
}

/* Üstte ince şerit: tarayıcı bildirim izni henüz sorulmadıysa */
export function NotifyPrompt() {
  const [perm, setPerm] = useState(() => (supported() ? Notification.permission : 'unsupported'));
  const [hidden, setHidden] = useState(() => store.get('notify-dismissed') === '1');
  if (perm !== 'default' || hidden) return null;
  const ask = async () => { try { setPerm(await Notification.requestPermission()); } catch { setPerm('denied'); } };
  return (
    <div className="handover" role="region" aria-label="Bildirim izni" style={{ display: 'flex', gap: 12, alignItems: 'center', flexWrap: 'wrap', justifyContent: 'space-between' }}>
      <span>Yeni görev ve duyuru için tarayıcı bildirimi almak üzere izin verin. (Yalnızca uygulama bir sekmede açıkken çalışır.)</span>
      <span style={{ display: 'flex', gap: 8 }}>
        <button type="button" className="btn sm" onClick={ask}>Bildirimleri aç</button>
        <button type="button" className="btn ghost sm" onClick={() => { store.set('notify-dismissed', '1'); setHidden(true); }}>Şimdi değil</button>
      </span>
    </div>
  );
}
