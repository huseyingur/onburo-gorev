import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createBackGuard, guardLeave } from '../lib/navguard.js';

function fakeWin(hash = '#checkin') {
  const on = {}; const states = [null]; const queue = [];
  const win = {
    location: { hash, pathname: '/' },
    history: {
      get state() { return states[states.length - 1]; },
      pushState: s => states.push(s),
      replaceState: (s, t, url) => { states[states.length - 1] = s; win.location.hash = url.startsWith('#') ? url : ''; },
      go: k => { states.length += k; queue.push('popstate'); },
    },
    addEventListener: (t, f) => (on[t] ||= []).push(f),
    removeEventListener: (t, f) => { on[t] = (on[t] || []).filter(x => x !== f); },
    setTimeout: f => queue.push(f),
    fire(t) { const e = { state: states[states.length - 1], stopped: false, preventDefault() {}, stopImmediatePropagation() { this.stopped = true; } }; (on[t] || []).forEach(f => f(e)); return e; },
    run() { while (queue.length) { const q = queue.shift(); if (q === 'popstate') win.fire('popstate'); else q(); } },
    back() { states.pop(); return win.fire('popstate'); },
    depth: () => states.length - 1,
  };
  return win;
}

test('geri tuşu yalnız en üstteki pencereyi kapatır ve geçmişte artık kayıt kalmaz', () => {
  const win = fakeWin(); const push = createBackGuard(win); const log = [];
  const a = push(() => { log.push('a'); a(); });
  const b = push(() => { log.push('b'); b(); });
  win.back(); win.run();
  assert.deepEqual(log, ['b']);
  win.back(); win.run();
  assert.deepEqual(log, ['b', 'a']);
  assert.equal(win.depth(), 0);
});

test('soru penceresiyle birlikte kapanan pencerelerin kayıtları birlikte silinir', () => {
  const win = fakeWin(); const push = createBackGuard(win);
  const a = push(() => {}); const b = push(() => {});
  b(); a(); win.run();
  assert.equal(win.depth(), 0);
});

test('kaydedilmemiş sonuç varken sayfa değişimi durdurulur, onaylanırsa yapılır', async () => {
  const win = fakeWin(); let answer = false;
  guardLeave(win, () => true, () => Promise.resolve(answer));
  win.location.hash = '#mine';
  assert.equal(win.fire('hashchange').stopped, true);
  assert.equal(win.location.hash, '#checkin');
  await null; await null;
  answer = true; win.location.hash = '#mine'; win.fire('hashchange');
  await null; await null;
  assert.equal(win.location.hash, '#mine');
});

test('oturum kapatma ve kaydedilmiş sonuç engellenmez', () => {
  const win = fakeWin();
  guardLeave(win, () => true, () => Promise.resolve(false));
  win.location.hash = '';
  assert.equal(win.fire('hashchange').stopped, false);
});

test('penceresiz kayda dönüş Next.js yönlendiricisine geçer, pencere kaydı geçmez', () => {
  const win = fakeWin(); const push = createBackGuard(win);
  push(() => {}); push(() => {});
  assert.equal(win.back().stopped, true);
});

// Next.js ekranı popstate'te değiştirir (hashchange'den önce): form kapanmadan orada da durdurulmalı
test('popstate aşamasında da durdurulur; ardından gelen hashchange yeni bir şey yapmaz', async () => {
  const win = fakeWin(); let soru = 0;
  guardLeave(win, () => true, () => { soru++; return Promise.resolve(false); });
  win.location.hash = '#mine';
  assert.equal(win.fire('popstate').stopped, true);
  assert.equal(win.location.hash, '#checkin');
  assert.equal(win.fire('hashchange').stopped, false);
  await null; await null;
  assert.equal(soru, 1);
});

// Next.js history.replaceState'i sarar; damgasız yazılan kayda dönülünce sayfa yenilenir ve yazılanlar silinir
test('adres geri alınırken tarayıcının kendi replaceState\'i ve korunan sayfanın kaydı kullanılır', () => {
  const win = fakeWin(); const yazilan = [];
  const native = win.history.replaceState;
  win.History = { prototype: { replaceState: native } };
  win.history.replaceState = s => yazilan.push(s); // Next.js sarmalı
  win.history.pushState({ __NA: true });
  guardLeave(win, () => true, () => Promise.resolve(false));
  win.history.pushState(null); win.location.hash = '#mine';
  win.fire('popstate');
  assert.equal(win.location.hash, '#checkin');
  assert.deepEqual(win.history.state, { __NA: true });
  assert.equal(yazilan.length, 0);
});
