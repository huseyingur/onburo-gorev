import { createClient } from '@supabase/supabase-js';
import { noStoreFetch } from '../../../lib/nostore';
import { takeAttempt, clearAttempt } from '../../../lib/ratelimit';

export const dynamic = 'force-dynamic';

export async function POST(req) {
  const pepper = process.env.PIN_PEPPER;
  if (!pepper) return Response.json({ error: 'Sunucu ayarı eksik (PIN_PEPPER).' }, { status: 500 });
  const { username, pin } = await req.json().catch(() => ({}));
  const u = String(username || '').trim().toLowerCase();
  if (!u || !pin) return Response.json({ error: 'Kullanıcı adı ve PIN girin.' }, { status: 400 });

  // Deneme sınırı: kullanıcı başına 15 dakikada 5, IP başına 20 hatalı deneme. Veritabanı hatasında giriş engellenmez.
  const admin = process.env.SUPABASE_SERVICE_ROLE_KEY ? createClient(process.env.NEXT_PUBLIC_SUPABASE_URL, process.env.SUPABASE_SERVICE_ROLE_KEY, { auth: { persistSession: false }, global: { fetch: noStoreFetch } }) : null;
  const ip = (req.headers.get('x-forwarded-for') || '').split(',')[0].trim() || 'yok';
  const keys = [`u:${u}`, `ip:${ip}`];
  let ids = [];
  if (admin) {
    // Veritabanı hatasında giriş engellenmez
    const t = await takeAttempt(admin, keys, [5, 20]);
    if (t.blocked) return Response.json({ error: 'Çok fazla hatalı deneme. 15 dakika sonra tekrar deneyin.' }, { status: 429 });
    ids = t.ids || [];
  }

  const sb = createClient(process.env.NEXT_PUBLIC_SUPABASE_URL, process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY, { auth: { persistSession: false }, global: { fetch: noStoreFetch } });
  const { data, error } = await sb.auth.signInWithPassword({ email: `${u}@onburo.local`, password: `${pin}${pepper}` });
  if (error || !data.session) {
    return Response.json({ error: 'Kullanıcı adı veya PIN hatalı.' }, { status: 401 });
  }
  if (admin) await clearAttempt(admin, keys[0], ids);
  return Response.json({ access_token: data.session.access_token, refresh_token: data.session.refresh_token });
}
