/* Vardiya kontrollerinin veritabanından okunan parçaları (db: Supabase istemcisi; testte sahtesi verilir) */
import { fetchAll } from '../fetchall.js';
import { voucherIlerleme, kayitIlerleme, eksikIlerleme } from './durum.js';
import { reconcile } from '../kayit/verify.js';

export const TABLO = { kayit: 'kb_sessions', voucher: 'checkin_reports', eksik: 'eb_sessions' };

/* { kayıt id: { tamam, toplam } } */
export async function ilerlemeler(db, tur, ids) {
  if (!ids.length) return {};
  const grup = (rows, k) => rows.reduce((m, r) => ((m[r[k]] ||= []).push(r), m), {});
  const out = {};
  if (tur === 'voucher') {
    const rows = grup(await fetchAll(() => db.from('checkin_report_rows').select('id,report_id,durum,takip_durumu').in('report_id', ids).order('id')), 'report_id');
    for (const id of ids) {
      const r = (rows[id] || []).map(x => ({ id: x.id, status: x.durum }));
      out[id] = voucherIlerleme(r, Object.fromEntries((rows[id] || []).map(x => [x.id, { s: x.takip_durumu }])));
    }
    return out;
  }
  const [sess, entries] = await Promise.all([
    fetchAll(() => db.from(TABLO[tur]).select(tur === 'kayit' ? 'id,pms' : 'id,items,guncel').in('id', ids).order('id')),
    fetchAll(() => db.from(tur === 'kayit' ? 'kb_entries' : 'eb_entries').select('*').in('session_id', ids).order('id'))
  ]);
  const by = grup(entries, 'session_id');
  for (const s of sess) out[s.id] = tur === 'kayit' ? kayitIlerleme(reconcile(s.pms, by[s.id] || [])) : eksikIlerleme(s.items, by[s.id] || [], s.guncel);
  return out;
}

/* Voucher raporunun satırları (fetchAll dizi döndürür, hatayı fırlatır) */
export const voucherSatirlari = (db, reportId) => fetchAll(() => db.from('checkin_report_rows').select('*').eq('report_id', reportId).order('sira'));
