'use client';
/* Ortak arayüz bileşenleri: simgeler, pencere, onay, bildirim, menü, form alanı, durum blokları.
   Ek bağımlılık yoktur; tüm stiller globals.css içindeki değişkenlerden gelir. */
import { cloneElement, createContext, useCallback, useContext, useEffect, useLayoutEffect, useId, useRef, useState } from 'react';
import { errText } from '../lib/errtext';
import { createBackGuard } from '../lib/navguard';

/* ---------- Simgeler (24x24, çizgi) ---------- */
const ICONS = {
  mine: 'M9 11l3 3 8-8 M20 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11',
  shift: 'M12 7v5l3 2 M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18z',
  plan: 'M4 6h16v14H4z M4 10h16 M8 3v4 M16 3v4 M8 14h2 M14 14h2',
  handover: 'M4 5h16v11H9l-5 4z M8 9h8 M8 12h5',
  checkin: 'M9 4h6v3H9z M9 5H6v15h12V5h-3 M8.5 13.5l2.5 2.5 4.5-5',
  request: 'M6 10a6 6 0 0 1 12 0c0 6 2 7 2 7H4s2-1 2-7 M10 20a2 2 0 0 0 4 0',
  groups: 'M9 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7z M3 20a6 6 0 0 1 12 0 M16 5a3 3 0 0 1 0 6 M18 14a5 5 0 0 1 3 5',
  bilgi: 'M4 10v4h3l8 5V5L7 10z M18 9a4 4 0 0 1 0 6',
  wiki: 'M5 4h10a3 3 0 0 1 3 3v13H8a3 3 0 0 1-3-3z M5 17a3 3 0 0 1 3-3h10',
  egitim: 'M2 9l10-5 10 5-10 5z M6 11.5V16c0 1.5 2.7 3 6 3s6-1.5 6-3v-4.5 M22 9v6',
  manage: 'M12 5v14 M5 12h14',
  un: 'M10 11a3.5 3.5 0 1 0 0-7 3.5 3.5 0 0 0 0 7z M4 20a6 6 0 0 1 12 0 M17 8h5',
  report: 'M5 20V10 M12 20V4 M19 20v-7',
  users: 'M12 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z M4 21a8 8 0 0 1 16 0',
  audit: 'M7 3h10v18l-5-3-5 3z M9.5 8h5 M9.5 11.5h5',
  usage: 'M3 12h4l3-8 4 16 3-8h4',
  ops: 'M4 4h7v7H4z M13 4h7v4h-7z M13 11h7v9h-7z M4 14h7v6H4z',
  envanter: 'M3 8l9-5 9 5v9l-9 4-9-4z M3 8l9 4 9-4 M12 12v9',
  setup: 'M12 16V4 M7 9l5-5 5 5 M4 16v4h16v-4',
  roles: 'M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z M12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6z',
  settings: 'M4 7h9 M19 7h1 M16 4.5v5 M4 17h1 M11 17h9 M8 14.5v5',
  menu: 'M4 7h16 M4 12h16 M4 17h16',
  more: 'M5 12h.01 M12 12h.01 M19 12h.01',
  note: 'M5 4h14v12l-4 4H5z M15 20v-4h4 M8 9h8 M8 12.5h5',
  close: 'M6 6l12 12 M18 6L6 18',
  left: 'M15 5l-7 7 7 7',
  right: 'M9 5l7 7-7 7',
  down: 'M5 9l7 7 7-7',
  search: 'M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14z M20 20l-4-4',
  alert: 'M12 4l9 16H3z M12 10v4 M12 17h.01',
  out: 'M10 4H5v16h5 M14 8l4 4-4 4 M8 12h10',
};
export function Icon({ name, size = 18 }) {
  return (
    <svg className="ic" width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={name === 'more' ? 3 : 1.75} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true" focusable="false">
      <path d={ICONS[name]} />
    </svg>
  );
}

export { errText };

/* ---------- Bildirimler ---------- */
let pushToast = () => {};
export const toast = (text, opts = {}) => pushToast({ text, ...opts });
export function Toasts() {
  const [list, setList] = useState([]); const next = useRef(0);
  const drop = useCallback(id => setList(l => l.filter(x => x.id !== id)), []);
  useEffect(() => {
    pushToast = t => {
      const id = ++next.current;
      setList(l => [...l.slice(-2), { id, ...t }]);
      setTimeout(() => drop(id), t.error || t.action ? 7000 : 3500);
    };
    return () => { pushToast = () => {}; };
  }, [drop]);
  return (
    <div className="toasts" aria-live="polite">
      {list.map(t => (
        <div key={t.id} className={`toast ${t.error ? 'is-error' : ''}`} role={t.error ? 'alert' : 'status'}>
          <span>{t.text}</span>
          {t.action && <button type="button" onClick={() => { drop(t.id); t.action(); }}>{t.actionLabel || 'Geri al'}</button>}
          <button type="button" aria-label="Bildirimi kapat" onClick={() => drop(t.id)}><Icon name="close" size={16} /></button>
        </div>
      ))}
    </div>
  );
}

/* ---------- Pencere (dialog) ---------- */
const stack = []; // üstteki pencere Esc ve odak yönetimini alır
let backGuard = null; // geri tuşu üstteki pencereyi kapatır
const FOCUSABLE = 'a[href],button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),summary,[tabindex]:not([tabindex="-1"])';

const CleanCtx = createContext(() => {});
/* Kaydettikten sonra pencerede açık kalan formlar için: "kaydedilmemiş bilgi" işaretini sıfırlar */
export const useModalClean = () => useContext(CleanCtx);

export function Modal({ title, subtitle, onClose, children, size }) {
  const box = useRef(null); const dirty = useRef(false); const titleId = useId();
  const closeRef = useRef(onClose); useLayoutEffect(() => { closeRef.current = onClose; });
  const clean = useCallback(() => { dirty.current = false; }, []);
  // Yazılmış ama kaydedilmemiş bilgi varken yanlışlıkla kapanmayı önler
  const tryClose = useCallback(async () => {
    if (dirty.current && !(await ask({ title: 'Değişiklikler kaydedilmedi', body: 'Pencereyi kapatırsanız yazdıklarınız silinir.', confirm: 'Kaydetmeden kapat', cancel: 'Düzenlemeye dön', danger: true }))) return;
    closeRef.current();
  }, []);
  useEffect(() => {
    const me = {}; stack.push(me);
    const prev = document.activeElement;
    const el = box.current;
    const first = el.querySelector('[data-autofocus]') || el;
    first.focus();
    const key = e => {
      if (stack[stack.length - 1] !== me) return;
      if (e.key === 'Escape') { e.preventDefault(); tryClose(); }
      if (e.key === 'Tab') {
        const f = [...el.querySelectorAll(FOCUSABLE)].filter(x => x.offsetParent !== null);
        if (!f.length) return;
        if (e.shiftKey && (document.activeElement === f[0] || document.activeElement === el)) { e.preventDefault(); f[f.length - 1].focus(); }
        else if (!e.shiftKey && document.activeElement === f[f.length - 1]) { e.preventDefault(); f[0].focus(); }
      }
    };
    document.addEventListener('keydown', key);
    document.body.classList.add('modal-open');
    const release = (backGuard ||= createBackGuard(window))(() => tryClose());
    return () => {
      release();
      document.removeEventListener('keydown', key);
      stack.splice(stack.indexOf(me), 1);
      if (!stack.length) document.body.classList.remove('modal-open');
      if (prev?.isConnected) prev.focus();
    };
  }, [tryClose]);
  return (
    <div className="modal" onMouseDown={e => { if (e.target === e.currentTarget) tryClose(); }}>
      <div className={`dialog ${size ? `dialog-${size}` : ''}`} role="dialog" aria-modal="true" aria-labelledby={titleId} tabIndex={-1} ref={box}>
        <div className="dialog-head">
          <div>
            <h2 id={titleId}>{title}</h2>
            {subtitle && <p className="meta">{subtitle}</p>}
          </div>
          <button type="button" className="btn quiet icon" aria-label="Kapat" onClick={tryClose}><Icon name="close" /></button>
        </div>
        <CleanCtx.Provider value={clean}>
          <div className="dialog-body" onInput={() => { dirty.current = true; }}>{children}</div>
        </CleanCtx.Provider>
      </div>
    </div>
  );
}

/* ---------- Onay / metin sorma (window.confirm ve window.prompt yerine) ---------- */
let openAsk = null;
export const ask = opts => (openAsk ? openAsk(opts) : Promise.resolve(window.confirm(opts.title)));
export function AskHost() {
  const [q, setQ] = useState(null);
  useEffect(() => {
    openAsk = opts => new Promise(resolve => setQ({ ...opts, resolve }));
    return () => { openAsk = null; };
  }, []);
  if (!q) return null;
  const done = v => { setQ(null); q.resolve(v); };
  return <AskDialog q={q} done={done} />;
}
function AskDialog({ q, done }) {
  const text = q.input !== undefined;
  const [v, setV] = useState(q.input || '');
  const none = text ? null : false;
  return (
    <Modal title={q.title} onClose={() => done(none)} size="sm">
      <form onSubmit={e => { e.preventDefault(); if (text && !v.trim()) return; done(text ? v.trim() : true); }} onInput={e => e.stopPropagation()}>
        {q.body && <p className="dialog-text">{q.body}</p>}
        {text && <Field label={q.label} required><input value={v} onChange={e => setV(e.target.value)} data-autofocus maxLength={200} /></Field>}
        <div className="actions">
          <button className={`btn ${q.danger ? 'danger-solid' : ''}`}>{q.confirm || 'Onayla'}</button>
          <button type="button" className="btn ghost" onClick={() => done(none)} data-autofocus={!text && q.danger ? true : undefined}>{q.cancel || 'Vazgeç'}</button>
        </div>
      </form>
    </Modal>
  );
}

/* ---------- Eylem menüsü (⋯) ---------- */
export function Menu({ label = 'Diğer işlemler', items }) {
  const [open, setOpen] = useState(false); const [up, setUp] = useState(false);
  const root = useRef(null); const btn = useRef(null);
  const list = items.filter(Boolean);
  useEffect(() => {
    if (!open) return;
    const outside = e => { if (!root.current.contains(e.target)) setOpen(false); };
    const key = e => { if (e.key === 'Escape') { setOpen(false); btn.current.focus(); } };
    document.addEventListener('pointerdown', outside); document.addEventListener('keydown', key);
    root.current.querySelector('.menu-list button')?.focus({ preventScroll: true });
    return () => { document.removeEventListener('pointerdown', outside); document.removeEventListener('keydown', key); };
  }, [open]);
  if (!list.length) return null;
  const toggle = () => { setUp(window.innerHeight - btn.current.getBoundingClientRect().bottom < list.length * 46 + 90); setOpen(!open); };
  return (
    <div className="menu" ref={root}>
      <button type="button" ref={btn} className="btn quiet icon" aria-label={label} aria-expanded={open} onClick={toggle}><Icon name="more" /></button>
      {open && (
        <div className={`menu-list ${up ? 'up' : ''}`}>
          {list.map(x => <button key={x.label} type="button" className={x.danger ? 'is-danger' : ''} onClick={() => { setOpen(false); btn.current.focus(); x.onClick(); }}>{x.label}</button>)}
        </div>
      )}
    </div>
  );
}

/* ---------- Form alanı: etiketi girişe bağlar ---------- */
export function Field({ label, hint, required, optional, wide, children }) {
  const id = useId();
  return (
    <div className={`field ${wide ? 'wide' : ''}`}>
      <label htmlFor={id}>{label}{required && <span className="req" aria-hidden="true"> *</span>}{optional && <span className="opt"> (isteğe bağlı)</span>}</label>
      {cloneElement(children, { id, required: required || children.props.required, 'aria-describedby': hint ? `${id}-h` : undefined })}
      {hint && <div className="hint" id={`${id}-h`}>{hint}</div>}
    </div>
  );
}

/* Tarih ve saat: tarayıcı dilinden bağımsız gg/aa/yyyy ve 24 saat */
const dmy = v => (v ? v.split('-').reverse().join('/') : 'gg/aa/yyyy');
export function DateInput({ className = '', value, ...rest }) {
  const open = e => { try { e.currentTarget.showPicker(); } catch {} };
  return (
    <span className={`datein ${className}`}>
      <span className={value ? undefined : 'is-empty'} aria-hidden="true">{dmy(value)}</span>
      <Icon name="down" size={16} />
      <input {...rest} type="date" lang="en-GB" value={value} onClick={open} />
    </span>
  );
}
const two = n => String(n).padStart(2, '0');
const HOURS = Array.from({ length: 24 }, (_, n) => two(n));
const MINUTES = Array.from({ length: 60 }, (_, n) => two(n));
export function TimeInput({ value, onChange, required, id, ...rest }) {
  const [h = '', m = ''] = (value || '').split(':');
  const emit = (hh, mm) => onChange({ target: { value: hh ? `${hh}:${mm || '00'}` : '' } });
  return (
    <span className="timein">
      <select id={id} aria-label="Saat" aria-describedby={rest['aria-describedby']} required={required} value={h} onChange={e => emit(e.target.value, m)}><option value="">--</option>{HOURS.map(x => <option key={x}>{x}</option>)}</select>
      <b aria-hidden="true">:</b>
      <select aria-label="Dakika" value={m.slice(0, 2)} disabled={!h} onChange={e => emit(h, e.target.value)}>{!h && <option value="">--</option>}{MINUTES.map(x => <option key={x}>{x}</option>)}</select>
    </span>
  );
}

/* Az sayıda seçenek için yan yana düğmeler */
export function Segmented({ label, value, options, onChange }) {
  return (
    <div className="seg" role="group" aria-label={label}>
      {options.map(([k, l]) => <button key={k} type="button" aria-pressed={value === k} onClick={() => onChange(k)}>{l}</button>)}
    </div>
  );
}

export function SearchBox({ value, onChange, label }) {
  return (
    <div className="search">
      <Icon name="search" size={16} />
      <input type="search" value={value} onChange={e => onChange(e.target.value)} placeholder={label} aria-label={label} />
    </div>
  );
}

/* ---------- Durumlar ---------- */
export const Msg = ({ children, ok }) => (children ? <div className={ok ? 'ok-msg' : 'err'} role={ok ? 'status' : 'alert'}>{children}</div> : null);

export function Loading({ rows = 3 }) {
  return (
    <div className="skeletons" role="status">
      <span className="sr">Yükleniyor…</span>
      {Array.from({ length: rows }, (_, i) => <div key={i} className="skeleton" />)}
    </div>
  );
}

export function LoadError({ error, onRetry }) {
  return (
    <div className="state is-error" role="alert">
      <Icon name="alert" size={22} />
      <b>Bilgiler yüklenemedi</b>
      <p>{errText(error)}</p>
      {onRetry && <button type="button" className="btn" onClick={onRetry}>Tekrar dene</button>}
    </div>
  );
}

export function Empty({ title, children, action }) {
  return (
    <div className="state">
      <b>{title}</b>
      {children && <p>{children}</p>}
      {action}
    </div>
  );
}
