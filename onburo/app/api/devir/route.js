import { createClient } from '@supabase/supabase-js';
import { noStoreFetch } from '../../../lib/nostore';

export const dynamic = 'force-dynamic';

const client = key => createClient(process.env.NEXT_PUBLIC_SUPABASE_URL, key, { auth: { persistSession: false, autoRefreshToken: false }, global: { fetch: noStoreFetch } });
const bad = (m, s = 400) => Response.json({ error: m }, { status: s });

// Vardiya devri imzaları. İmzalayanın PIN'i burada doğrulanır; veritabanı fonksiyonları yalnızca sunucudan çağrılabilir.
// username boşsa imzalayan oturumdaki kullanıcıdır (devralan aynı bilgisayarda kendi kullanıcı adı + PIN'ini girebilir).
export async function POST(req) {
  const pepper = process.env.PIN_PEPPER;
  if (!pepper || !process.env.SUPABASE_SERVICE_ROLE_KEY) return bad('Sunucu ayarı eksik.', 500);
  const sb = client(process.env.SUPABASE_SERVICE_ROLE_KEY);
  const token = (req.headers.get('authorization') || '').replace('Bearer ', '');
  const { data: session } = token ? await sb.auth.getUser(token) : { data: {} };
  if (!session?.user) return bad('Oturum doğrulanamadı. Çıkış yapıp tekrar girin.', 401);

  const b = await req.json().catch(() => ({}));
  if (!['devret', 'al', 'iade'].includes(b.action)) return bad('Geçersiz işlem.');
  const username = String(b.username || '').trim().toLowerCase();
  const email = username ? `${username}@onburo.local` : session.user.email || '';
  if (!email.endsWith('@onburo.local')) return bad('İmza için PIN ile giriş yapan bir hesap gerekir.');
  const pin = String(b.pin || '');
  if (!pin) return bad('PIN girin.');

  // Deneme sınırı: imzalayan başına 15 dakikada 5 hatalı PIN
  const key = `devir:${email}`;
  const { count } = await sb.from('login_attempts').select('id', { count: 'exact', head: true }).eq('key', key).gte('at', new Date(Date.now() - 15 * 60e3).toISOString());
  if ((count || 0) >= 5) return bad('Çok fazla hatalı deneme. 15 dakika sonra tekrar deneyin.', 429);
  const check = await client(process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY).auth.signInWithPassword({ email, password: `${pin}${pepper}` });
  if (check.error || !check.data.user) { await sb.from('login_attempts').insert({ key }); return bad('PIN hatalı.'); }
  await sb.from('login_attempts').delete().eq('key', key);
  const p_user = check.data.user.id;

  const { error } = b.action === 'devret'
    ? await sb.rpc('devir_ver', { p_user, p_date: b.date, p_shift: b.shift, p_cash: b.cash_path, p_reasons: b.reasons || {} })
    : b.action === 'al'
      ? await sb.rpc('devir_al', { p_user, p_id: b.id })
      : await sb.rpc('devir_iade', { p_user, p_id: b.id, p_reason: b.reason });
  if (error) return bad(error.message);
  return Response.json({ ok: true });
}
