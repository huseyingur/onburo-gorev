'use client';
/* Rol yetkileri: kullanıcı grubu x modül (gör / ekle / değiştir / sil). Yönetici ve Manager her zaman tam yetkili. */
import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { GROUPS } from '../lib/util';
import { Field, toast, errText } from './ui';

export const MODULES = {
  operasyon: { label: 'Haftalık Operasyon', page: 'ops' },
  vardiya_plani: { label: 'Çalışma Planım', page: 'plan' },
  vardiya: { label: 'Vardiya Görevleri', page: 'shift' },
  devir: { label: 'Vardiya Notları', page: 'handover', acts: ['add', 'delete'] },
  vardiya_kapat: { label: 'Vardiyayı Kapat / Devral', page: 'kapat' },
  devir_takip: { label: 'Devir Geçmişi', page: 'devirler' },
  gruplar: { label: 'Grup Operasyonları', page: 'groups', acts: ['add', 'edit', 'delete'] },
  checkin: { label: 'Vardiya Kontrolleri', page: 'checkin', acts: ['add', 'edit', 'delete'] },
  kort: { label: 'Kort Rezervasyon', page: 'kort', only: ['supervisor', 'shift_leader', 'rezidans', 'santralist', 'kort'] },
  bilgilendirmeler: { label: 'Duyuru Merkezi', page: 'bilgi', acts: ['add', 'edit', 'delete'] },
};
const ACTS = { view: 'Gör', add: 'Ekle', edit: 'Değiştir', delete: 'Sil' };
const full = group => GROUPS[group]?.role === 'admin';

export function canFor(rows, profile) {
  return (module, act) => {
    if (!profile?.active) return false;
    if (profile.role === 'admin') return true;
    const r = rows.find(x => x.user_group === profile.user_group && x.module === module);
    if (!r) return act === 'view' || profile.role === 'supervisor'; // kayıt yoksa eski davranış
    return !!r[`can_${act}`];
  };
}

export const pageVisible = (page, can) => {
  const m = Object.keys(MODULES).find(k => MODULES[k].page === page);
  return !m || can(m, 'view');
};

export function usePermissions(userId, ver) {
  const [rows, setRows] = useState([]);
  const reload = useCallback(async () => {
    if (!userId) { setRows([]); return; }
    const { data, error } = await supabase.from('role_permissions').select('*');
    if (!error) setRows(data || []);
  }, [userId]);
  useEffect(() => { reload(); }, [reload, ver]); // eslint-disable-line react-hooks/set-state-in-effect -- veri yükleme; sonuç state’e yazılır
  return [rows, reload];
}

export function PermissionsCard({ c }) {
  const groups = Object.keys(GROUPS).filter(k => !full(k));
  const [group, setGroup] = useState(groups[0]);
  const [busy, setBusy] = useState(false);
  const row = m => c.permRows.find(r => r.user_group === group && r.module === m)
    || { user_group: group, module: m, can_view: true, can_add: false, can_edit: false, can_delete: false };
  const set = async (m, act, on) => {
    const next = { ...row(m), [`can_${act}`]: on };
    if (act === 'view' && !on) Object.assign(next, { can_add: false, can_edit: false, can_delete: false });
    if (act !== 'view' && on) next.can_view = true;
    setBusy(true);
    const { error } = await supabase.from('role_permissions').upsert(next, { onConflict: 'user_group,module' });
    if (error) toast('Kaydedilemedi: ' + errText(error), { error: true });
    await c.reloadPerms();
    setBusy(false);
  };
  return (
    <div className="card">
      <h2>Modül yetkileri</h2>
      <p className="meta">Yönetici ve Manager her zaman tam yetkilidir. Ana sayfa herkese açıktır. “—” olan yetkiler bu bölümde kullanılmaz.</p>
      <Field label="Kullanıcı grubu"><select value={group} onChange={e => setGroup(e.target.value)}>{groups.map(k => <option key={k} value={k}>{GROUPS[k].label}</option>)}</select></Field>
      <table>
        <thead><tr><th>Modül</th>{Object.values(ACTS).map(a => <th key={a}>{a}</th>)}</tr></thead>
        <tbody>
          {Object.entries(MODULES).map(([m, def]) => (
            <tr key={m}>
              <td>{def.label}</td>
              {Object.entries(ACTS).map(([act, label]) => (
                <td key={act}>{(!def.only || def.only.includes(group)) && (act === 'view' || def.acts?.includes(act))
                  ? <input type="checkbox" aria-label={`${def.label}: ${label}`} checked={!!row(m)[`can_${act}`]} disabled={busy} onChange={e => set(m, act, e.target.checked)} />
                  : '—'}</td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}
