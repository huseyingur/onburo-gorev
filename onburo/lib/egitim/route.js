/* Eğitim adresleri (#egitim/...). Saf fonksiyonlar, Node'da test edilir.
     #egitim                  ana sayfa (personel: bölümlerim; yazar: programlar)
     #egitim/programlar       programlar (yalnızca yazarlar)
     #egitim/program/<uuid>   program ağacı (yazar); uuid = program
     #egitim/duzenle/<uuid>   bölüm düzenleyici (yazar); uuid = bölüm
     #egitim/bolum/<uuid>     bölüm sayfası (personel; 2. aşama)
     #egitim/ders/<uuid>      ders (personel; 2. aşama); uuid = alt bölüm
     #egitim/test/<uuid>      bölüm testi (personel; 2. aşama); uuid = bölüm
     #egitim/mentor           mentor ekranı (mentor ve yazarlar; 2. aşama)
     #egitim/atama            atama (yazar; 2. aşama)
     #egitim/rapor            ilerleme raporu (yazarlar hepsini, mentor yalnızca kendi personelini; 3. aşama)
     #egitim/tekrar/<uuid>                tekrar bölümü (personel; 4. aşama); uuid = tekrar ataması
     #egitim/tekrar/<uuid>/ders/<uuid>    tekrar dersi; ikinci uuid = alt bölüm
     #egitim/tekrar/<uuid>/test           tekrar bölüm testi */

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const KIMLIKSIZ = ['programlar', 'mentor', 'atama', 'rapor'];
const KIMLIKLI = ['program', 'duzenle', 'bolum', 'ders', 'test'];
// Yalnızca yazarların (Yönetici, Manager) açabildiği görünümler
const YAZAR_GORUNUMLERI = ['programlar', 'program', 'duzenle', 'atama'];

// "#egitim/" sonrası kısım → { view, id? }. Bilinmeyen veya bozuk adres ana sayfa olur; kimlik küçük harfe çevrilir.
export function parseEgitimRoute(rest) {
  const r = typeof rest === 'string' ? rest.replace(/\/+$/, '') : '';
  if (r === '') return { view: 'home' };
  if (KIMLIKSIZ.includes(r)) return { view: r };
  const parcalar = r.split('/');
  if (parcalar.length === 2 && KIMLIKLI.includes(parcalar[0]) && UUID_RE.test(parcalar[1])) {
    return { view: parcalar[0], id: parcalar[1].toLowerCase() };
  }
  if (parcalar[0] === 'tekrar' && UUID_RE.test(parcalar[1] || '')) {
    const id = parcalar[1].toLowerCase();
    if (parcalar.length === 2) return { view: 'tekrar', id };
    if (parcalar.length === 3 && parcalar[2] === 'test') return { view: 'tekrartest', id };
    if (parcalar.length === 4 && parcalar[2] === 'ders' && UUID_RE.test(parcalar[3])) return { view: 'tekrarders', id, altId: parcalar[3].toLowerCase() };
  }
  return { view: 'home' };
}

// Asıl yetki veritabanındadır (RLS ve işlevler); bu yalnızca ekranı korur. Bilinmeyen görünüm ve eksik yetki bilgisi reddedilir.
export function routeAllowed(route, { isEditor = false, isMentor = false } = {}) {
  if (!route || typeof route.view !== 'string') return false;
  if (YAZAR_GORUNUMLERI.includes(route.view)) return !!isEditor;
  if (route.view === 'mentor' || route.view === 'rapor') return !!(isMentor || isEditor);
  return ['home', 'bolum', 'ders', 'test', 'tekrar', 'tekrarders', 'tekrartest'].includes(route.view);
}

export const egitimHref = {
  home: '#egitim',
  programlar: '#egitim/programlar',
  mentor: '#egitim/mentor',
  atama: '#egitim/atama',
  rapor: '#egitim/rapor',
  program: (id) => `#egitim/program/${id}`,
  duzenle: (id) => `#egitim/duzenle/${id}`,
  bolum: (id) => `#egitim/bolum/${id}`,
  ders: (id) => `#egitim/ders/${id}`,
  test: (id) => `#egitim/test/${id}`,
  tekrar: (atama) => `#egitim/tekrar/${atama}`,
  tekrarDers: (atama, alt) => `#egitim/tekrar/${atama}/ders/${alt}`,
  tekrarTest: (atama) => `#egitim/tekrar/${atama}/test`,
};
