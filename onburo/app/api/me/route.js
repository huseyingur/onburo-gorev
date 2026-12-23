import { createClient } from '@supabase/supabase-js';
import { noStoreFetch } from '../../../lib/nostore';
import { takeAttempt, clearAttempt } from '../../../lib/ratelimit';

export const dynamic = 'force-dynamic';

const client = key => createClient(process.env.NEXT_PUBLIC_SUPABASE_URL, key, { auth: { persistSession: false, autoRefreshToken: false }, global: { fetch: noStoreFetch } });
const bad = (m, s = 400) => Response.json({ error: m }, { status: s });

// Kullanıcı yalnızca kendi kaydına erişir: kimlik her zaman oturum anahtarından alınır
async function current(req) {
  if (!process.env.SUPABASE_SERVICE_ROLE_KEY) return { err: bad('Sunucu ayarı eksik (SUPABASE_SERVICE_ROLE_KEY).', 500) };
  const sb = client(process.env.SUPABASE_SERVICE_ROLE_KEY);
  const token = (req.headers.get('authorization') || '').replace('Bearer ', '');
  const { data } = token ? await sb.auth.getUser(token) : { data: {} };
  if (!data?.user) return { err: bad('Oturum doğrulanamadı. Çıkış yapıp tekrar girin.', 401) };
  const { data: p } = await sb.from('profiles').select('active,notify_email').eq('id', data.user.id).single();
  if (!p?.active) return { err: bad('Hesap pasif.', 403) };
  return { sb, user: data.user, profile: p };
}

const pinUser = user => (user.email || '').endsWith('@onburo.local');

export async function GET(req) {
  const m = await current(req); if (m.err) return m.err;
  return Response.json({ notify_email: m.profile.notify_email || '', hasPin: pinUser(m.user) });
}

// Hatırlatma e-postası (boş = e-posta gönderilmez)
export async function PATCH(req) {
  const m = await current(req); if (m.err) return m.err;
  const b = await req.json().catch(() => ({}));
  const mail = String(b.notify_email || '').trim();
  if (mail && (mail.length > 200 || !/^[^\s@,;]+@[^\s@,;]+\.[^\s@,;]+$/.test(mail))) return bad('Geçerli bir e-posta adresi girin.');
  const { error } = await m.sb.from('profiles').update({ notify_email: mail || null }).eq('id', m.user.id);
  if (error) return bad(error.message, 500);
  return Response.json({ ok: true });
}

// PIN değiştirme: mevcut PIN doğrulanır; 15 dakikada en çok 5 hatalı deneme
export async function POST(req) {
  const pepper = process.env.PIN_PEPPER; if (!pepper) return bad('Sunucu ayarı eksik (PIN_PEPPER).', 500);
  const m = await current(req); if (m.err) return m.err;
  if (!pinUser(m.user)) return bad('Bu hesap e-posta ile giriş yapıyor; PIN kullanmıyor.');
  const b = await req.json().catch(() => ({}));
  const oldPin = String(b.old_pin || ''), pin = String(b.new_pin || '');
  if (!/^\d{4,6}$/.test(pin)) return bad('Yeni PIN 4 ila 6 rakam olmalı.');
  if (pin === oldPin) return bad('Yeni PIN mevcut PIN ile aynı olamaz.');

  const key = `pin:${m.user.id}`;
  const t = await takeAttempt(m.sb, [key], [5]);
  if (t.error) return bad('PIN şu anda değiştirilemiyor. Biraz sonra tekrar deneyin.', 500);
  if (t.blocked) return bad('Çok fazla hatalı deneme. 15 dakika sonra tekrar deneyin.', 429);

  const anon = client(process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY);
  const check = await anon.auth.signInWithPassword({ email: m.user.email, password: `${oldPin}${pepper}` });
  if (check.error) return bad('Mevcut PIN hatalı.');

  const { error } = await m.sb.auth.admin.updateUserById(m.user.id, { password: `${pin}${pepper}` });
  if (error) return bad(error.message, 500);
  await clearAttempt(m.sb, key);
  // Şifre değişince eski oturumlar geçersiz olur; bu cihaz için yeni oturum döndürülür
  const { data } = await client(process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY).auth.signInWithPassword({ email: m.user.email, password: `${pin}${pepper}` });
  return Response.json({ ok: true, access_token: data?.session?.access_token, refresh_token: data?.session?.refresh_token });
}
