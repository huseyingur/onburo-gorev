'use client';
/* Bilgi Merkezi: personel ekranları (ana sayfa, kategori, acil, sayfa, arama). Yönetim ve düzenleyici sonraki aşamada. */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { TZ } from '../lib/util';
import { WIKI_CATEGORIES, categoryLabel } from '../lib/wiki/categories';
import { visiblePages } from '../lib/wiki/blocks';
import { fold, searchPages } from '../lib/wiki/search';
import { parseWikiRoute, routeAllowed, wikiHref } from '../lib/wiki/route';
import { useHashRest } from './shell';
import { useLoad, Loaded, PageHead, fetchAll } from './data';
import { Empty, SearchBox } from './ui';
import { Blocks } from './wikiblocks';

const SELECT = 'id, category, title, blocks, sort_order, published_at, updated_at, archived_at';
// Yalnızca yayındaki sayfalar. Yönetici hesabı (ve rol önizlemesi) arşivlileri de görebildiği için sorguda süzülür
// ve sonuç ayrıca visiblePages ile süzülür (ikisi birden: biri unutulsa da arşivli sayfa personele görünmez).
const yukle = () => fetchAll(() => supabase.from('wiki_pages').select(SELECT).is('archived_at', null));

const sirala = (a, b) => (a.sort_order - b.sort_order) || String(a.title).localeCompare(String(b.title), 'tr');
const tarih = (iso) => (iso ? new Date(iso).toLocaleDateString('tr-TR', { day: 'numeric', month: 'long', year: 'numeric', timeZone: TZ }) : '—');

function Satir({ page, snippet }) {
  return (
    <a className="wk-row" href={wikiHref.page(page.id)}>
      <span className="wk-row-ust"><b>{page.title}</b><span className="badge">{categoryLabel(page.category)}</span></span>
      {snippet && <span className="meta">{snippet}</span>}
    </a>
  );
}

function BulunamadiSayfa() {
  return (
    <>
      <PageHead page="wiki" />
      <Empty title="Sayfa bulunamadı" action={<a className="btn" href={wikiHref.home}>Bilgi Merkezi</a>}>
        Bu sayfa kaldırılmış olabilir veya adres yanlış.
      </Empty>
    </>
  );
}

function Ana({ pages }) {
  const [q, setQ] = useState('');
  if (!pages.length) {
    return (<><PageHead page="wiki" /><Empty title="Henüz sayfa yok">Sayfalar Yönetici veya Manager tarafından eklenir.</Empty></>);
  }
  const arama = fold(q).length >= 2;
  const sonuc = arama ? searchPages(pages, q) : [];
  const acil = pages.filter((p) => p.category === 'acil').sort(sirala);
  const kategoriler = WIKI_CATEGORIES.filter((k) => k.key !== 'acil')
    .map((k) => ({ ...k, n: pages.filter((p) => p.category === k.key).length })).filter((k) => k.n > 0);
  return (
    <>
      <PageHead page="wiki" sub="Prosedürler, görev tanımları ve otel bilgileri" />
      <div className="wk-search"><SearchBox value={q} onChange={setQ} label="Bilgi Merkezinde ara" /></div>
      {arama ? (
        sonuc.length
          ? <div className="wk-list">{sonuc.map((r) => <Satir key={r.page.id} page={r.page} snippet={r.snippet} />)}</div>
          : <Empty title="Aranan bilgi bulunamadı." />
      ) : (
        <>
          {acil.length > 0 && (
            <section className="wk-acil" aria-labelledby="wk-acil-b">
              <h2 id="wk-acil-b"><a href={wikiHref.acil}>Acil durum</a></h2>
              <ul>{acil.map((p) => <li key={p.id}><a href={wikiHref.page(p.id)}>{p.title}</a></li>)}</ul>
            </section>
          )}
          <nav className="wk-cats" aria-label="Kategoriler">
            {kategoriler.map((k) => (
              <a key={k.key} className="wk-cat" href={wikiHref.cat(k.key)}>
                <span>{k.label}</span><span className="badge">{k.n}</span>
              </a>
            ))}
          </nav>
        </>
      )}
    </>
  );
}

function Liste({ title, category, pages, acil }) {
  const liste = pages.filter((p) => p.category === category).sort(sirala);
  return (
    <>
      <a className="wk-back" href={wikiHref.home}>← Bilgi Merkezi</a>
      <PageHead page="wiki" title={title} />
      {liste.length
        ? <div className={`wk-list${acil ? ' is-acil' : ''}`}>{liste.map((p) => <Satir key={p.id} page={p} />)}</div>
        : <Empty title="Bu kategoride sayfa yok" />}
    </>
  );
}

function Sayfa({ page }) {
  const geri = page.category === 'acil' ? wikiHref.acil : wikiHref.cat(page.category);
  return (
    <article className={page.category === 'acil' ? 'wk-sayfa is-acil' : 'wk-sayfa'}>
      <a className="wk-back" href={geri}>← {WIKI_CATEGORIES.find((k) => k.key === page.category)?.label || 'Bilgi Merkezi'}</a>
      <PageHead page="wiki" title={page.title} sub={`${categoryLabel(page.category)} · Son güncelleme: ${tarih(page.updated_at || page.published_at)}`} />
      <Blocks blocks={page.blocks} />
    </article>
  );
}

export default function WikiScreen({ c }) {
  const route = parseWikiRoute(useHashRest());
  const s = useLoad(yukle, c.ver, []);
  const pages = visiblePages(s.data); // her zaman yeniden süzülür

  if (!routeAllowed(route, c.isAdmin)) {
    return (
      <>
        <PageHead page="wiki" />
        <div className="notice is-warn" role="alert">Bu ekran için yetkiniz yok. <a href={wikiHref.home}>Bilgi Merkezi'ne dön</a></div>
      </>
    );
  }
  if (route.view === 'admin' || route.view === 'edit') {
    return (<><PageHead page="wiki" /><Empty title="Bu ekran sonraki aşamada eklenecek" /></>);
  }
  return (
    <>
      {s.loading && <PageHead page="wiki" />}
      <Loaded s={s}>
        {route.view === 'home' && <Ana pages={pages} />}
        {route.view === 'acil' && <Liste title="Acil durum" category="acil" pages={pages} acil />}
        {route.view === 'cat' && <Liste title={WIKI_CATEGORIES.find((k) => k.key === route.category).label} category={route.category} pages={pages} acil={route.category === 'acil'} />}
        {route.view === 'page' && (() => {
          const p = pages.find((x) => x.id === route.id);
          return p ? <Sayfa page={p} /> : <BulunamadiSayfa />;
        })()}
      </Loaded>
    </>
  );
}
