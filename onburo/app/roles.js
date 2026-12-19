'use client';
/* Rol önizleme (yalnızca yönetici): ekranlar seçilen rolün gözünden, salt okunur açılır. */
import { useState } from 'react';
import { GROUPS } from '../lib/util';
import { PAGES, allowed } from './shell';
import { Field } from './ui';
import { PermissionsCard, canFor } from './perms';

export const SAMPLE_ID = '00000000-0000-0000-0000-000000000000';

/* Seçilen kullanıcının (yoksa örnek kullanıcının) profili */
export function previewProfile(preview, people) {
  const g = GROUPS[preview.group];
  return people.find(p => p.id === preview.userId)
    || { id: SAMPLE_ID, full_name: `${g.label} (örnek)`, role: g.role, user_group: preview.group, active: true };
}

export function RolesScreen({ c, Head, onStart }) {
  return (<>
    <Head page="roles" sub="Grupların yetkilerini düzenleyin ve ekranlarını önizleyin" />
    <PermissionsCard c={c} />
    {Object.keys(GROUPS).map(k => <RoleCard key={k} k={k} people={c.people} permRows={c.permRows} onStart={onStart} />)}
  </>);
}

function RoleCard({ k, people, permRows, onStart }) {
  const g = GROUPS[k];
  const users = people.filter(p => p.active && p.user_group === k);
  const [userId, setUserId] = useState('');
  const isAdmin = g.role === 'admin'; const isMgr = isAdmin || g.role === 'supervisor';
  const pages = Object.keys(PAGES).filter(p => allowed(p, isMgr, isAdmin, canFor(permRows, { active: true, role: g.role, user_group: k })));
  return (
    <div className="card">
      <h2>{g.label} <span className="badge">{users.length} kullanıcı</span></h2>
      <p className="meta">Menü: {pages.map(p => PAGES[p].label).join(', ')}</p>
      <Field label="Kimin gözünden"><select value={userId} onChange={e => setUserId(e.target.value)}>
        <option value="">Örnek kullanıcı (görev atanmamış)</option>
        {users.map(p => <option key={p.id} value={p.id}>{p.full_name || p.username}</option>)}
      </select></Field>
      <div className="actions"><button type="button" className="btn" onClick={() => onStart({ group: k, userId })}>Önizle</button></div>
    </div>
  );
}
