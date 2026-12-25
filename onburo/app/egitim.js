'use client';
/* Eğitim: giriş ekranı ve adres yönlendirmesi. 1. aşamada yalnızca içerik yazımı vardır (Yönetici ve Manager):
   Programlar, program ağacı ve bölüm düzenleyicisi. Personel ekranları (bölüm, ders, test, mentor) sonraki aşamalardadır.
   Asıl yetki veritabanındadır (RLS ve işlevler); bu ekran yalnızca c.isAdmin için açılır. */
import { parseEgitimRoute, routeAllowed, egitimHref } from '../lib/egitim/route';
import { useHashRest } from './shell';
import { PageHead } from './data';
import { EgitimAdmin } from './egitimadmin';
import EgitimEdit from './egitimedit';

// 1. aşamada çizilen görünümler; öteki adresler (bölüm, ders, test, mentor, atama, rapor) ana sayfaya düşer
const ACIK = ['home', 'programlar', 'program', 'duzenle'];

export default function EgitimScreen({ c }) {
  const rota = parseEgitimRoute(useHashRest());
  if (!routeAllowed(rota, { isEditor: c.isAdmin, isMentor: false })) {
    return (
      <>
        <PageHead page="egitim" />
        <div className="notice is-warn" role="alert">Bu ekran için yetkiniz yok. <a href={egitimHref.home}>Eğitim'e dön</a></div>
      </>
    );
  }
  const route = ACIK.includes(rota.view) ? rota : { view: 'home' };
  if (!c.isAdmin) {
    return (
      <>
        <PageHead page="egitim" />
        <div className="notice is-warn" role="alert">Eğitim bölümleri henüz personele açılmadı.</div>
      </>
    );
  }
  if (route.view === 'duzenle') return <EgitimEdit c={c} id={route.id} />;
  return <EgitimAdmin c={c} programId={route.view === 'program' ? route.id : null} />;
}
