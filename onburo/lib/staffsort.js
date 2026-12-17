/* Personel sıralaması: önce bölüm (Yönetim en üstte), bölüm içinde göreve, sonra işe giriş tarihine göre */
const up = v => (v || '').toLocaleUpperCase('tr').trim();
const RANK = { FOM: 0, 'FO SUPERVISOR': 1, 'SHIFT LEADER': 2, RECEPTIONIST: 3, 'SANTRALİST': 4, BELLCAPTAIN: 1, INCHARGE: 2, BELLBOY: 3, 'BUGGY DRIVER': 4 };
export const isFom = s => up(s.title) === 'FOM';
export const groupOf = s => (isFom(s) ? 'Yönetim' : s.department || 'Diğer');
const GROUPS = ['Yönetim', 'Resepsiyon', 'Bell Team', 'Buggy Team', 'Rezidans'];
export const groupRank = g => { const i = GROUPS.indexOf(g); return i < 0 ? GROUPS.length : i; };
export const compareStaff = (a, b) =>
  (RANK[up(a.title)] ?? 9) - (RANK[up(b.title)] ?? 9) ||
  (a.hired_on || '9999-12-31').localeCompare(b.hired_on || '9999-12-31') ||
  (a.sort_order || 0) - (b.sort_order || 0);
