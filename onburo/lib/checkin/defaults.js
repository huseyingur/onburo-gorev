/* Check-in Kontrol varsayılan ayarları. Gerçek değerler Supabase tablolarında düzenlenir (supabase/migration_v46.sql aynı değerleri tohumlar). */

// Sıra önemlidir: ilk eşleşen kazanır (ULTRAALLINCLUSIVE, ALLINCLUSIVE'den önce gelmeli). Sağdaki kod PMS "Pan Tipi" ile aynı olmalı.
export const DEFAULT_CONCEPTS = [
  { voucher_key: 'ULTRAHERSEYDAHIL', pms_code: 'UHD' },
  { voucher_key: 'ULTRAALLINCLUSIVE', pms_code: 'UHD' },
  { voucher_key: 'ALLINCLUSIVE', pms_code: 'AI' },
  { voucher_key: 'HERSEYDAHIL', pms_code: 'AI' }
];
// Voucher oda anahtarı -> PMS oda anahtarı (tahmindir, PMS adlarıyla doğrulanmalı)
export const DEFAULT_ALIASES = [
  { voucher_key: 'RESIDENCE11', pms_key: 'RESIDENCEDELUXE11' },
  { voucher_key: 'RESIDENCE10', pms_key: 'RESIDENCESTUDIO10' }
];
// Voucher beklenmeyen acentalar: "voucher yüklenmedi" uyarısından hariç tutulur
export const DEFAULT_EXCLUDED_AGENCIES = ['INDIVIDUAL', 'BOOKING.COM'];
export const DEFAULT_RETENTION_DAYS = 30;

export const defaultSettings = () => ({
  concepts: DEFAULT_CONCEPTS.map(x => ({ ...x })),
  aliases: DEFAULT_ALIASES.map(x => ({ ...x })),
  excludedAgencies: [...DEFAULT_EXCLUDED_AGENCIES]
});
