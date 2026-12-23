/* Supabase / ağ hatalarını anlaşılır Türkçe metne çevirir (saf) */
const BY_CODE = {
  42501: 'Bu işlem için yetkiniz yok.',
  23505: 'Bu kayıt zaten var.',
  23503: 'Bağlı kayıtlar olduğu için işlem yapılamadı.',
};
const UNKNOWN = 'Beklenmeyen bir hata oluştu.';

export function errText(e) {
  const m = e?.message || (typeof e === 'string' ? e : '');
  if (/failed to fetch|network|load failed/i.test(m)) return 'Bağlantı kurulamadı. İnternetinizi kontrol edip tekrar deneyin.';
  if (BY_CODE[e?.code]) return BY_CODE[e.code];
  if (e?.code === 'P0001') return m || UNKNOWN; // veritabanı işlevlerinin kendi Türkçe iletisi
  if (e?.code) return `İşlem yapılamadı. Tekrar deneyin. (${e.code})`;
  if (e instanceof TypeError || e?.name === 'StorageApiError' || e?.__isStorageError) return UNKNOWN;
  return m || UNKNOWN;
}
