/* Telefonun / tarayıcının geri tuşu ve kaydedilmemiş bilgiyle sayfadan ayrılma korumaları (saf: pencere dışarıdan verilir). */

/* Geri tuşu en üstteki pencereyi kapatır: her açık pencere geçmişe bir kayıt ekler.
   onBack pencereyi kapatmayabilir (kaydedilmemiş bilgi sorusu); bu yüzden tüketilen kayıt hemen geri konur. */
export function createBackGuard(win, later = fn => win.setTimeout(fn, 0)) {
  const stack = []; let ignore = 0; let queued = false; let n = 0;
  const add = e => win.history.pushState({ ...(win.history.state || {}), pencere: e.id }, '');
  // Yakalama aşaması: Next.js, kendi damgası (__NA) olmayan bir kayda dönülünce sayfayı yeniler; bizim kayıtlarımız ona ulaşmaz
  win.addEventListener('popstate', ev => {
    if (ev.state && ev.state.pencere !== undefined && !ev.state.__NA) ev.stopImmediatePropagation();
    if (ignore) { ignore--; return; }
    const top = [...stack].reverse().find(e => !e.dead);
    if (!top) return;
    add(top);
    top.onBack();
  }, true);
  // Aynı anda kapanan pencerelerin kayıtları tek seferde silinir; başka sayfaya geçildiyse geçmişe dokunulmaz
  const flush = () => {
    queued = false;
    let dead = 0;
    while (stack.length && stack[stack.length - 1].dead) { stack.pop(); dead++; }
    if (!dead || win.history.state?.pencere === undefined) return;
    ignore++;
    win.history.go(-dead);
  };
  return function push(onBack) {
    const e = { id: ++n, onBack, dead: false };
    stack.push(e); add(e);
    return () => { e.dead = true; if (!queued) { queued = true; later(flush); } };
  };
}

/* Kaydedilmemiş sonuç varken yenileme / sekme kapama ve sayfa değiştirme sorulur.
   dirty(): korunacak bilgi var mı; confirmLeave(): "ayrılsın mı" (Promise<boolean>). Dönen işlev korumayı kaldırır. */
export function guardLeave(win, dirty, confirmLeave) {
  const at = win.location.hash; const kayit = win.history.state; let asking = false; let allowed = false;
  const unload = e => { if (dirty()) { e.preventDefault(); e.returnValue = ''; } };
  const changed = e => {
    const to = win.location.hash;
    if (allowed || to === at || !dirty()) return;
    if (!to) return; // oturum kapatma: adres boşaltılır, engellenmez
    e.stopImmediatePropagation(); // ekran değişmeden önce yakalanır
    // Next.js'in sardığı replaceState damgasız kayıt yazar, o kayda dönülünce sayfa yenilenir: tarayıcınınki kullanılır
    const yaz = win.History?.prototype.replaceState || win.history.replaceState;
    yaz.call(win.history, kayit, '', at || win.location.pathname);
    if (asking) return;
    asking = true;
    confirmLeave().then(leave => { asking = false; if (leave) { allowed = true; win.location.hash = to; } });
  };
  win.addEventListener('beforeunload', unload);
  // Next.js ekranı popstate'te değiştirir ve korunan form hashchange'den önce kapanır: iki olay da yakalanır
  win.addEventListener('popstate', changed, true);
  win.addEventListener('hashchange', changed, true);
  return () => { win.removeEventListener('beforeunload', unload); win.removeEventListener('popstate', changed, true); win.removeEventListener('hashchange', changed, true); };
}
