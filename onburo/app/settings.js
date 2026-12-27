'use client';
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { useDevicePrefs } from '../lib/prefs';
import { sysNotify } from './notify';
import { Field, Segmented, Msg, Loading, LoadError, toast, errText } from './ui';

const BGS = [['default', 'Varsayılan', '#f6f7f9'], ['cream', 'Krem', '#faf5e8'], ['blue', 'Mavi', '#eaf1fc'], ['green', 'Yeşil', '#ebf6ee'], ['gray', 'Gri', '#e8ebf0'], ['rose', 'Pembe', '#fceef1']];

async function api(method, body) {
  const { data } = await supabase.auth.getSession();
  const r = await fetch('/api/me', { method, headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${data.session?.access_token || ''}` }, body: body && JSON.stringify(body) });
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(j.error || 'İşlem başarısız.');
  return j;
}

export function SettingsScreen({ account, Head }) {
  const { prefs, loaded, error } = account;
  const [dev, saveDev] = useDevicePrefs();
  const set = async f => { const e = await account.save(f); if (e) toast('Kaydedilemedi: ' + errText(e), { error: true }); };
  const [perm, setPerm] = useState(() => (typeof window !== 'undefined' && 'Notification' in window ? Notification.permission : 'unsupported'));
  const allow = async () => { try { setPerm(await Notification.requestPermission()); } catch { setPerm('denied'); } };

  const [me, setMe] = useState(null); const [loadErr, setLoadErr] = useState(null); const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true; setLoadErr(null); // eslint-disable-line react-hooks/set-state-in-effect -- veri yükleme; sonuç state’e yazılır
    api('GET').then(d => { if (live) setMe(d); }).catch(e => { if (live) setLoadErr(e); });
    return () => { live = false; };
  }, [attempt]);

  return (<>
    <Head page="settings" sub="Kişisel ayarlarınız" />

    <section className="card settings">
      <h2>Görünüm</h2>
      {!loaded && <Loading rows={2} />}
      {loaded && error && <Msg>{'Görünüm ayarları yüklenemedi: ' + errText(error)}</Msg>}
      {loaded && !error && (<>
        <div className="setrow"><span>Tema</span><Segmented label="Tema" value={prefs.theme} onChange={v => set({ theme: v })} options={[['system', 'Sistem'], ['light', 'Açık'], ['dark', 'Koyu']]} /></div>
        <div className="setrow"><span>Arka plan rengi</span>
          <div className="swatches" role="group" aria-label="Arka plan rengi">
            {BGS.map(([k, label, color]) => <button key={k} type="button" className="swatch" style={{ background: color }} aria-pressed={prefs.bg === k} onClick={() => set({ bg: k })}>{label}</button>)}
          </div>
        </div>
        <p className="meta">Arka plan rengi yalnızca açık temada görünür.</p>
        <div className="setrow"><span>Yazı boyutu</span><Segmented label="Yazı boyutu" value={prefs.font} onChange={v => set({ font: v })} options={[['normal', 'Normal'], ['large', 'Büyük']]} /></div>
        <div className="setrow"><span>Açılış sayfası</span><Segmented label="Açılış sayfası" value={prefs.start_page} onChange={v => set({ start_page: v })} options={[['mine', 'Bugün'], ['shift', 'Vardiya'], ['handover', 'Devir']]} /></div>
      </>)}
    </section>

    <section className="card settings">
      <h2>Bildirimler</h2>
      <p className="meta">Bu cihaz için geçerlidir. Duyuru hatırlatmaları kapatılamaz.</p>
      <label className="toggle"><input type="checkbox" checked={dev.notify} onChange={e => saveDev({ notify: e.target.checked })} />Görev bildirimleri</label>
      <label className="toggle"><input type="checkbox" checked={dev.sound} onChange={e => saveDev({ sound: e.target.checked })} />Bildirim sesi</label>
      {perm === 'denied' && <div className="notice is-warn">Tarayıcı bildirimleri engellenmiş. Tarayıcının site ayarlarından izin verin.</div>}
      {perm === 'unsupported' && <p className="meta">Bu tarayıcı sistem bildirimini desteklemiyor; bildirimler uygulama içinde görünür.</p>}
      <div className="actions">
        {perm === 'default' && <button type="button" className="btn" onClick={allow}>Tarayıcı iznini ver</button>}
        <button type="button" className="btn ghost" disabled={!dev.notify} onClick={() => sysNotify('Deneme bildirimi', 'Bildirimler çalışıyor.', 'test', 'settings')}>Deneme bildirimi</button>
      </div>
    </section>

    <section className="card settings">
      <h2>Güvenlik</h2>
      <div className="setrow"><span>Otomatik çıkış (bu cihaz)</span><Segmented label="Otomatik çıkış" value={dev.logoutMin} onChange={v => saveDev({ logoutMin: v })} options={[[0, 'Kapalı'], [15, '15 dk'], [30, '30 dk'], [60, '60 dk']]} /></div>
      <p className="meta">Seçilen süre boyunca işlem yapılmazsa oturum kapanır. Ortak bilgisayarlar için önerilir.</p>
      {me?.hasPin && <PinForm />}
    </section>

    <section className="card settings">
      <h2>E-posta</h2>
      {!me && !loadErr && <Loading rows={1} />}
      {loadErr && <LoadError error={loadErr} onRetry={() => setAttempt(a => a + 1)} />}
      {me && <MailForm initial={me.notify_email} />}
    </section>
  </>);
}

function PinForm() {
  const empty = { old: '', pin: '', again: '' };
  const [f, setF] = useState(empty); const [msg, setMsg] = useState(null); const [busy, setBusy] = useState(false);
  const field = (k, label) => <Field label={label}><input type="password" inputMode="numeric" maxLength={6} autoComplete={k === 'old' ? 'current-password' : 'new-password'} value={f[k]} onChange={e => setF({ ...f, [k]: e.target.value.replace(/\D/g, '') })} required /></Field>;
  const submit = async e => {
    e.preventDefault(); setMsg(null);
    if (f.pin.length < 4) { setMsg({ text: 'Yeni PIN 4 ila 6 rakam olmalı.' }); return; }
    if (f.pin !== f.again) { setMsg({ text: 'Yeni PIN tekrarı eşleşmiyor.' }); return; }
    setBusy(true);
    try {
      const j = await api('POST', { old_pin: f.old, new_pin: f.pin });
      if (j.access_token) await supabase.auth.setSession({ access_token: j.access_token, refresh_token: j.refresh_token });
      else await supabase.auth.signOut({ scope: 'local' });
      setF(empty); setMsg({ text: 'PIN değiştirildi.', ok: true }); toast('PIN değiştirildi.');
    } catch (x) { setMsg({ text: errText(x) }); }
    setBusy(false);
  };
  return (
    <form onSubmit={submit}>
      <h3>PIN değiştir</h3>
      <div className="grid">{field('old', 'Mevcut PIN')}{field('pin', 'Yeni PIN (4-6 rakam)')}{field('again', 'Yeni PIN tekrar')}</div>
      {msg && <Msg ok={msg.ok}>{msg.text}</Msg>}
      <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Değiştiriliyor…' : "PIN'i değiştir"}</button></div>
    </form>
  );
}

function MailForm({ initial }) {
  const [mail, setMail] = useState(initial); const [msg, setMsg] = useState(null); const [busy, setBusy] = useState(false);
  const submit = async e => {
    e.preventDefault(); setMsg(null); setBusy(true);
    try { await api('PATCH', { notify_email: mail }); setMsg({ text: mail.trim() ? 'E-posta kaydedildi.' : 'E-posta kaldırıldı.', ok: true }); }
    catch (x) { setMsg({ text: errText(x) }); }
    setBusy(false);
  };
  return (
    <form onSubmit={submit}>
      <Field label="Hatırlatma e-postası" hint="Günlük görev hatırlatması bu adrese gönderilir. Boş bırakılırsa e-posta gönderilmez."><input type="email" value={mail} onChange={e => setMail(e.target.value)} autoComplete="email" /></Field>
      {msg && <Msg ok={msg.ok}>{msg.text}</Msg>}
      <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button></div>
    </form>
  );
}
