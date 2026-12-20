/* Bilgi Merkezi adresleri (#wiki/...). Saf fonksiyonlar, Node'da test edilir.
     #wiki                 ana sayfa
     #wiki/acil            acil durum sayfaları
     #wiki/k/<kategori>    kategori listesi
     #wiki/<uuid>          sayfa
     #wiki/yonetim         yönetim listesi (yalnızca yazarlar)
     #wiki/duzenle/<uuid>  düzenleyici; uuid = taslak (yalnızca yazarlar) */
import { WIKI_CATEGORIES } from './categories.js';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// "#wiki/" sonrası kısım → { view: 'home' | 'acil' | 'admin' | 'cat' | 'edit' | 'page', category?, id? }. Bilinmeyen adres ana sayfa olur.
export function parseWikiRoute(rest) {
  const r = typeof rest === 'string' ? rest.replace(/\/+$/, '') : '';
  if (r === '') return { view: 'home' };
  if (r === 'acil') return { view: 'acil' };
  if (r === 'yonetim') return { view: 'admin' };
  if (UUID_RE.test(r)) return { view: 'page', id: r.toLowerCase() };
  const parcalar = r.split('/');
  if (parcalar.length === 2 && parcalar[0] === 'k' && WIKI_CATEGORIES.some((k) => k.key === parcalar[1])) {
    return { view: 'cat', category: parcalar[1] };
  }
  if (parcalar.length === 2 && parcalar[0] === 'duzenle' && UUID_RE.test(parcalar[1])) {
    return { view: 'edit', id: parcalar[1].toLowerCase() };
  }
  return { view: 'home' };
}

// Yönetim ve düzenleyici yalnızca yazarlara (Yönetici, Manager) açıktır; asıl yetki veritabanındadır, bu yalnızca ekranı korur.
export function routeAllowed(route, isEditor) {
  if (!route) return false;
  if (route.view === 'admin' || route.view === 'edit') return !!isEditor;
  return true;
}

export const wikiHref = {
  home: '#wiki',
  acil: '#wiki/acil',
  admin: '#wiki/yonetim',
  cat: (category) => `#wiki/k/${category}`,
  page: (id) => `#wiki/${id}`,
  edit: (id) => `#wiki/duzenle/${id}`,
};
