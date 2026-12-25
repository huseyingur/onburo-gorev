// PIN deneme sınırı. Sayım ve kayıt veritabanında tek işlemde yapılır (pin_attempt, v71).
// Dönüş: { blocked } ya da { ids } (başarıda silinecek kayıtlar).
export async function takeAttempt(admin, keys, limits) {
  const { data, error } = await admin.rpc('pin_attempt', { p_keys: keys, p_limits: limits });
  if (!error) return data ? { ids: data } : { blocked: true };
  // v71 henüz çalıştırılmadıysa eski yöntem: say, sonra ekle
  if (error.code !== 'PGRST202' && error.code !== '42883') return { error };
  const since = new Date(Date.now() - 15 * 60e3).toISOString();
  for (let i = 0; i < keys.length; i++) {
    const { count, error: e } = await admin.from('login_attempts').select('id', { count: 'exact', head: true }).eq('key', keys[i]).gte('at', since);
    if (e) return { error: e };
    if ((count || 0) >= limits[i]) return { blocked: true };
  }
  const added = await admin.from('login_attempts').insert(keys.map(key => ({ key }))).select('id');
  return added.error ? { error: added.error } : { ids: (added.data || []).map(r => r.id) };
}

// Başarılı işlem: kullanıcının sayacı sıfırlanır, bu denemenin diğer kayıtları (IP) silinir
export async function clearAttempt(admin, key, ids = []) {
  await admin.from('login_attempts').delete().eq('key', key);
  if (ids.length) await admin.from('login_attempts').delete().in('id', ids);
}
