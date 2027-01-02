import { teamOf } from '../util.js';

// Görev bağlantıları: görevdeki `link` değeri -> düğme yazısı ve gidilecek sayfa
export const LINKLER = {
  'sayim:resepsiyon': { label: 'Envanter sayımı (Resepsiyon)', hash: 'envanter/sayim/resepsiyon' },
  'sayim:bellboy_buggy': { label: 'Envanter sayımı (Bellteam)', hash: 'envanter/sayim/bellboy_buggy' },
  'sayim:rezidans': { label: 'Envanter sayımı (Rezidans)', hash: 'envanter/sayim/rezidans' },
  talep: { label: 'Depo talebi', hash: 'envanter/talep' },
  teslim: { label: 'Malzeme teslim alma', hash: 'envanter/teslim' }
};

// Düğme yalnız hedef sekmeyi açabilene gösterilir (app/envanter.js sekme ve departman kurallarıyla aynı)
export function linkAcik(key, { group, isMgr }) {
  if (!Object.hasOwn(LINKLER, key) || group === 'gr') return false;
  if (isMgr) return true;
  const ekip = teamOf(group);
  return key.startsWith('sayim:') ? key === `sayim:${ekip}` : ekip === 'bellboy_buggy';
}
