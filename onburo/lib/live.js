/* Canlı yenileme (saf): hangi tablo değişikliği açık sayfayı ilgilendirir.
   Listede olmayan tablo her sayfayı yeniler; ekranlar açılırken zaten baştan yüklenir. */
export const LIVE_TABLES = ['task_notes', 'task_items', 'cash_handovers', 'beo_groups', 'handover_notes', 'shift_closings', 'leave_requests',
  'hotel_imports', 'duty_managers', 'duty_manager_roster', 'hotel_events', 'hotel_vip_rules', 'duty_channels', 'duty_assignments',
  'env_urun', 'env_sayim', 'env_talep'];

const OPS_PAGES = ['mine', 'ops', 'setup', 'plan', 'gen']; // Bugün'deki günlük özet de operasyon verisini okur
const ENV_PAGES = ['envanter'];
const ONLY = { env_urun: ENV_PAGES, env_sayim: ENV_PAGES, env_talep: ENV_PAGES, hotel_imports: OPS_PAGES, duty_managers: OPS_PAGES, duty_manager_roster: OPS_PAGES, hotel_events: OPS_PAGES, hotel_vip_rules: OPS_PAGES };

export const relevant = (table, page) => !ONLY[table] || ONLY[table].includes(page);
