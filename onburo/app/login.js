'use client';
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { Field, Msg, errText } from './ui';

/* ---------- Giriş ---------- */
export function Login() {
  const [mode, setMode] = useState('pin');
  const [u, setU] = useState(''); const [pin, setPin] = useState('');
  const [email, setEmail] = useState(''); const [pw, setPw] = useState('');
  const [err, setErr] = useState(''); const [busy, setBusy] = useState(false);
  const go = async e => {
    e.preventDefault(); setErr(''); setBusy(true);
    try {
      if (mode === 'pin') {
        const r = await fetch('/api/login', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ username: u, pin }) });
        const j = await r.json().catch(() => ({}));
        if (!r.ok) setErr(j.error || 'Giriş başarısız.');
        else await supabase.auth.setSession({ access_token: j.access_token, refresh_token: j.refresh_token });
      } else {
        const { error } = await supabase.auth.signInWithPassword({ email, password: pw });
        if (error) setErr(/fetch|network/i.test(error.message) ? errText(error) : 'E-posta veya şifre hatalı.');
      }
    } catch (x) { setErr(errText(x)); }
    setBusy(false);
  };
  return (
    <main className="centered">
      <form className="login" onSubmit={go}>
        <span className="logo lg" aria-hidden="true">GS</span>
        <h1>Önbüro Görevler</h1>
        <p className="meta">Grand Sapphire</p>
        {mode === 'pin' ? (<>
          <Field label="Kullanıcı adı"><input value={u} onChange={e => setU(e.target.value)} autoComplete="username" autoCapitalize="none" spellCheck={false} autoFocus required /></Field>
          <Field label="PIN" hint="PIN'inizi unuttuysanız bir yöneticiden sıfırlamasını isteyin."><input type="password" inputMode="numeric" maxLength={6} value={pin} onChange={e => setPin(e.target.value.replace(/\D/g, ''))} autoComplete="current-password" required /></Field>
        </>) : (<>
          <Field label="E-posta"><input type="email" value={email} onChange={e => setEmail(e.target.value)} autoComplete="email" required /></Field>
          <Field label="Şifre"><input type="password" value={pw} onChange={e => setPw(e.target.value)} autoComplete="current-password" required /></Field>
        </>)}
        <Msg>{err}</Msg>
        <button className="btn block" disabled={busy}>{busy ? 'Giriş yapılıyor…' : 'Giriş yap'}</button>
        <button type="button" className="linkbtn" onClick={() => { setErr(''); setMode(mode === 'pin' ? 'mail' : 'pin'); }}>{mode === 'pin' ? 'Yönetici girişi' : 'Kullanıcı adı ve PIN ile giriş'}</button>
      </form>
    </main>
  );
}
