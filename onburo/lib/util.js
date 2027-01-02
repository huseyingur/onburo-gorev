export const TZ = 'Europe/Nicosia'; // otel saati: Kıbrıs (kışın UTC+2, yazın UTC+3)
export const SHIFT_END = { A: '16:00', B: '23:59', C: '08:00' };
export const SHIFT_START = { A: '08:00', B: '16:00', C: '00:01' }; // C vardiyası görev gününün ertesi sabahı başlar

export const todayStr = () => new Date().toLocaleDateString('sv-SE', { timeZone: TZ });
export const addDays = (s, n) => { const d = new Date(s + 'T00:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
export const monday = s => { const d = new Date(s + 'T00:00:00Z'); return addDays(s, -((d.getUTCDay() + 6) % 7)); };
export const dateOf = iso => new Date(iso).toLocaleDateString('sv-SE', { timeZone: TZ });
export const fmtD = s => new Date(s + 'T00:00:00Z').toLocaleDateString('tr-TR', { day: 'numeric', month: 'short', timeZone: 'UTC' });
export const fmtDT = iso => new Date(iso).toLocaleString('tr-TR', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit', timeZone: TZ });
export const toLocalInput = iso => new Date(iso).toLocaleString('sv-SE', { timeZone: TZ }).replace(' ', 'T').slice(0, 16);
export const timeOf = iso => new Date(iso).toLocaleTimeString('sv-SE', { timeZone: TZ, hour: '2-digit', minute: '2-digit' }); // "HH:MM"

// C (gece) vardiyası: "27 Kasım gece vardiyası" 28 Kasım 00:01'de başlar, 28 Kasım 08:00'de biter.
// Görevin tarihi (due_date) vardiyanın günüdür; son saati (due_at) ERTESİ günün sabahıdır.
export const NIGHT_END = '08:00';
// Operasyon günü 08:00'de başlar, ertesi gün 08:00'de biter (gece 00:00-08:00 arası hâlâ dünün gece vardiyası sürer)
export const opDayStr = () => new Date(Date.now() - 8 * 3600e3).toLocaleDateString('sv-SE', { timeZone: TZ });
// Son tarihten vardiya gününü bul: C vardiyasında son saat 00:00-08:00 ise bir önceki günün gece vardiyasıdır
export function shiftDateOf(shift, dueIso) {
  const d = dateOf(dueIso);
  return shift === 'C' && timeOf(dueIso) <= NIGHT_END ? addDays(d, -1) : d;
}

// Tekrarlayan şablon bu tarihte görev üretir mi?
export function occursOn(t, date) {
  const wd = new Date(date + 'T00:00:00Z').getUTCDay() || 7; // 1=Pzt..7=Paz
  if (t.recurrence === 'daily') return true;
  if (t.recurrence === 'weekly') return (t.weekdays || []).includes(wd);
  if (t.recurrence === 'monthly_first') return date.slice(8) === '01';
  if (t.recurrence === 'monthly_last') return addDays(date, 1).slice(8) === '01';
  return false;
}
// Kıbrıs duvar saatini ("2026-11-28" + "16:00") gerçek zaman anına (ISO, UTC) çevirir; yaz/kış saatini hesaba katar
const tzOffsetMs = ms => {
  const p = Object.fromEntries(new Intl.DateTimeFormat('en-CA', { timeZone: TZ, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit' })
    .formatToParts(new Date(ms)).map(x => [x.type, x.value]));
  return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) - Math.floor(ms / 1000) * 1000;
};
export function zonedIso(date, time) {
  const [y, mo, d] = date.split('-').map(Number); const [h, mi] = time.split(':').map(Number);
  const wall = Date.UTC(y, mo - 1, d, h, mi);
  let ms = wall - tzOffsetMs(wall);
  ms = wall - tzOffsetMs(ms);
  return new Date(ms).toISOString();
}
// Şablondan üretilen görevin son teslim zamanı (Kıbrıs saati)
export function dueFor(t, date) {
  if (t.due_after_min) { // "vardiya başladıktan N dakika sonra"
    const sd = t.shift === 'C' ? addDays(date, 1) : date;
    return new Date(new Date(zonedIso(sd, SHIFT_START[t.shift])).getTime() + t.due_after_min * 60e3).toISOString();
  }
  const time = (t.due_time || SHIFT_END[t.shift]).slice(0, 5);
  const day = t.shift === 'C' ? addDays(date, 1) : date; // C vardiyası ertesi sabah biter
  return zonedIso(day, time);
}

// Kullanıcı grupları ve rol gücü: görev derecesi (1 basit … 5 en zor) rol gücünü aşan kişiye atanamaz / onun tarafından tamamlanamaz
export const GROUPS = {
  admin: { label: 'Yönetici', role: 'admin' },
  manager: { label: 'Manager', role: 'admin' },
  supervisor: { label: 'Süpervizör', role: 'supervisor' },
  shift_leader: { label: 'Shift Leader', role: 'supervisor' },
  receptionist: { label: 'Resepsiyonist', role: 'receptionist' },
  santralist: { label: 'Santralist', role: 'receptionist' },
  rezidans: { label: 'Rezidans', role: 'receptionist' },
  bellboy: { label: 'Bellboy', role: 'receptionist' },
  bellcaptain: { label: 'Bellcaptain', role: 'receptionist' },
  buggy: { label: 'Buggy Driver', role: 'receptionist' },
  trainee: { label: 'Trainee', role: 'receptionist' },
  gr: { label: 'GR', role: 'receptionist' },
  kort: { label: 'Kort', role: 'receptionist' }
};
// Görev görünürlüğü için ekipler: görevin `audience` alanı boşsa (null) herkes görür; doluysa yalnızca seçili ekipler.
// Yönetici, Manager ve Süpervizör her zaman tüm görevleri görür.
export const TEAMS = {
  resepsiyon: { label: 'Resepsiyon grubu', groups: ['receptionist', 'santralist', 'trainee'] },
  bellboy_buggy: { label: 'Bellboy-Buggy grubu', groups: ['bellboy', 'buggy', 'bellcaptain'] },
  rezidans: { label: 'Rezidans grubu', groups: ['rezidans'] }
};
export const teamOf = g => Object.keys(TEAMS).find(k => TEAMS[k].groups.includes(g));
// Kullanıcının departmanı (ekip anahtarı); yönetim ve ekipsiz gruplar için null. Shift Leader resepsiyon sayılır.
export const deptOf = g => (g === 'shift_leader' ? 'resepsiyon' : teamOf(g) || null);
// Departman filtresi: görevin `audience` alanı doluysa ona, boşsa atanan kişilerin grubuna bakılır
export const inDept = (audience, groups, dept) => !dept || (audience?.length ? audience.includes(dept) : groups.some(g => deptOf(g) === dept));
export const seesTask = (p, t) => !t.audience?.length || p?.role === 'admin' || p?.role === 'supervisor' || t.assignee === p?.id || t.audience.includes(teamOf(p?.user_group));
// Görevi hangi kullanıcı grupları yapabilir (v60): liste boşsa herkes; yönetici ve süpervizör rolleri (Manager, Shift Leader dahil) her zaman yapabilir.
// Görev seçicideki gruplar ve altındaki roller. team: "Görevi hangi gruplar görsün?" seçimindeki ekip (Yönetim her zaman görünür)
export const ROLE_GROUPS = [
  { key: 'yonetim', label: 'Yönetim', team: null, roles: ['admin', 'manager', 'supervisor'] },
  { key: 'resepsiyon', label: 'Resepsiyon', team: 'resepsiyon', roles: ['shift_leader', 'receptionist', 'santralist'] },
  { key: 'bell', label: 'Bellteam', team: 'bellboy_buggy', roles: ['bellcaptain', 'bellboy', 'buggy'] },
  { key: 'rezidans', label: 'Rezidans', team: 'rezidans', roles: ['rezidans'] }
];
export const TASK_GROUPS = ROLE_GROUPS.flatMap(g => g.roles);
// Tekrarlayan görevler vardiya başına bir şablon olarak saklanır; vardiya dışında tüm ayarları aynı olanlar tek görev sayılır
const sorted = a => [...(a || [])].sort();
export const templateKey = t => JSON.stringify([t.title, t.description || '', t.category_id, t.recurrence, sorted(t.weekdays), t.kind || 'normal',
  (t.due_time || '').slice(0, 5), t.due_after_min || 0, sorted(t.allowed_groups), sorted(t.audience), t.link || null]);
export function groupTemplates(list) {
  const byKey = new Map();
  for (const t of list) {
    const k = templateKey(t); const gs = byKey.get(k) || [];
    let g = gs.find(x => !x.series.some(s => s.shift === t.shift)); // aynı vardiya iki kez aynı grupta olmaz
    if (!g) { g = { series: [] }; gs.push(g); }
    g.series.push(t); byKey.set(k, gs);
  }
  return [...byKey.values()].flat().map(g => { g.series.sort((a, b) => a.shift.localeCompare(b.shift)); return { series: g.series, t: g.series[0] }; });
}
export const NO_TASK_GROUPS = ['trainee', 'gr', 'kort']; // bu gruplara hiç görev atanmaz, görev tamamlayamazlar
export const visibleRoleGroups = audience => ROLE_GROUPS.filter(g => !g.team || !audience?.length || audience.includes(g.team));
// Liste boşsa NO_TASK_GROUPS dışındaki herkes; doluysa yalnızca listedeki gruplar (yönetim rolleri dahil, istisna yok)
/* Görevi tamamlayanın adı: kimlik boşsa sistem kapatmıştır (ör. vardiyası biten İletişim görevleri) */
export const completerName = (names, id) => names[id] || (id ? 'Bilinmiyor' : 'Sistem');
export const canTake = (p, allowed) => !!p && !NO_TASK_GROUPS.includes(p.user_group) && (!allowed?.length || allowed.includes(p.user_group));
