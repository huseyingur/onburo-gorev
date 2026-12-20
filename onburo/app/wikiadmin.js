'use client';
/* Bilgi Merkezi yönetimi (Yönetici ve Manager): sayfa listesi, taslaklar, arşiv ve sıra.
   Asıl yetki veritabanındadır (RLS); bu ekran yalnızca c.isAdmin için açılır. */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { WIKI_CATEGORIES, categoryLabel } from '../lib/wiki/categories';
import { moveInCategory } from '../lib/wiki/order';
import { startNewDraft, startEditDraft } from '../lib/wiki/draft';
import { tarih } from '../lib/wiki/date';
import { wikiHref } from '../lib/wiki/route';
import { useLoad, Loaded, PageHead, fetchAll } from './data';
import { Menu, Empty, Segmented, ask, toast, errText } from './ui';
import { FeedbackList } from './wikifeedback';
import { yedekIndir } from './wikibackup';

const BOS = { pages: [], drafts: [] };
const yukle = async () => {
  const [pages, drafts] = await Promise.all([
    fetchAll(() => supabase.from('wiki_pages').select('id, category, title, sort_order, published_at, updated_at, archived_at')),
    fetchAll(() => supabase.from('wiki_drafts').select('id, page_id, category, title, updated_at')),
  ]);
  return { pages, drafts };
};

const sirala = (a, b) => (a.sort_order - b.sort_order) || String(a.title).localeCompare(String(b.title), 'tr');
const git = (adres) => { window.location.hash = adres; };

// Yazma sonucu: hata veya 0 satır (RLS sessizce 0 satır döndürebilir) hata sayılır
async function yaz(sorgu) {
  const { data, error } = await sorgu;
  if (error) throw error;
  if (!data || !data.length) throw new Error('Değişiklik kaydedilmedi; yetkiniz olmayabilir veya kayıt silinmiş.');
}

// href yoksa (arşivdeki sayfa: personel ekranında açılmaz) satır bağlantı olmaz
function Satir({ baslik, rozet, meta, href, menu }) {
  const icerik = (
    <>
      <b>{baslik}</b>
      <span className="wk-arow-alt"><span className={`badge ${rozet[1]}`}>{rozet[0]}</span><span className="meta">{meta}</span></span>
    </>
  );
  return (
    <div className="wk-arow">
      {href ? <a className="wk-arow-ana" href={href}>{icerik}</a> : <div className="wk-arow-ana">{icerik}</div>}
      <Menu label={`${baslik} işlemleri`} items={menu} />
    </div>
  );
}

export function WikiAdmin({ c }) {
  const s = useLoad(yukle, c.ver, [], BOS);
  const [busy, setBusy] = useState(false);
  const [secilen, setSekme] = useState(null); // seçilmediyse: açık bildirim varsa Bildirimler, yoksa Sayfalar
  const sekme = secilen || (c.wikiCount > 0 ? 'bildirim' : 'sayfalar');
  const { pages, drafts } = s.data;

  // Her işlem: tekrar tıklamayı engelle, hatayı göster, sonunda (hata olsa da) listeyi yenile
  async function calistir(is, tamam) {
    if (busy) return;
    setBusy(true);
    try { await is(); if (tamam) toast(tamam); } catch (e) { toast(errText(e), { error: true }); } finally { setBusy(false); c.bump(); }
  }
  const [yedekte, setYedekte] = useState(false);
  async function yedekAl() {
    if (yedekte) return;
    setYedekte(true);
    try {
      const r = await yedekIndir();
      toast(`Yedek indirildi: ${r.sayfa} sayfa, ${r.taslak} taslak, ${r.foto} fotoğraf.`);
    } catch (e) { toast(errText(e), { error: true }); } finally { setYedekte(false); }
  }
  const yeniSayfa = () => calistir(async () => { git(wikiHref.edit(await startNewDraft({ db: supabase }))); });
  const duzenle = (p) => calistir(async () => { git(wikiHref.edit(await startEditDraft({ db: supabase, pageId: p.id }))); });
  const arsiv = (p, ac) => calistir(async () => {
    const onay = await ask(ac
      ? { title: 'Sayfa arşive alınsın mı?', body: `"${p.title}" personele görünmez olur. Arşivden geri çıkarabilirsiniz.`, confirm: 'Arşive al' }
      : { title: 'Sayfa arşivden çıkarılsın mı?', body: `"${p.title}" personele yeniden görünür.`, confirm: 'Arşivden çıkar' });
    if (!onay) return;
    await yaz(supabase.from('wiki_pages').update({ archived_at: ac ? new Date().toISOString() : null }).eq('id', p.id).select('id'));
  }, null);
  const tasi = (p, dir) => calistir(async () => {
    for (const r of moveInCategory(pages, p.id, dir)) {
      await yaz(supabase.from('wiki_pages').update({ sort_order: r.sort_order }).eq('id', r.id).select('id'));
    }
  });
  const taslakSil = (d, baslik) => calistir(async () => {
    const onay = await ask({ title: 'Taslak silinsin mi?', body: `"${baslik}" taslağındaki değişiklikler silinir. Yayındaki sayfa etkilenmez.`, confirm: 'Taslağı sil', danger: true });
    if (!onay) return;
    await yaz(supabase.from('wiki_drafts').delete().eq('id', d.id).select('id'));
  }, null);

  const taslakOf = new Map(drafts.filter((d) => d.page_id).map((d) => [d.page_id, d]));
  const yeniTaslaklar = drafts.filter((d) => !d.page_id).sort((a, b) => String(b.updated_at).localeCompare(String(a.updated_at)));
  const yayinda = pages.filter((p) => !p.archived_at);
  const arsivde = pages.filter((p) => p.archived_at).sort(sirala);

  return (
    <>
      <a className="wk-back" href={wikiHref.home}>← Bilgi Merkezi</a>
      <PageHead page="wiki" title="Yönetim" sub="Sayfaları ekleyin, düzenleyin, sıralayın ve arşive alın">
        <button type="button" className="btn ghost" disabled={busy || yedekte} onClick={yedekAl}>{yedekte ? 'Hazırlanıyor…' : 'Dışa aktar (yedek)'}</button>
        <button type="button" className="btn" disabled={busy} onClick={yeniSayfa}>Yeni sayfa</button>
      </PageHead>
      <Segmented label="Yönetim bölümleri" value={sekme} onChange={setSekme}
        options={[['bildirim', `Bildirimler${c.wikiCount > 0 ? ` (${c.wikiCount})` : ''}`], ['sayfalar', 'Sayfalar'], ['cozulen', 'Çözülenler']]} />
      {sekme === 'bildirim' && <FeedbackList c={c} />}
      {sekme === 'cozulen' && <FeedbackList c={c} resolved />}
      {sekme === 'sayfalar' && <Loaded s={s}>
        {!pages.length && !drafts.length && <Empty title="Henüz sayfa yok">"Yeni sayfa" ile ilk sayfayı yazın.</Empty>}

        {yeniTaslaklar.length > 0 && (
          <section className="wk-grup">
            <h2>Taslaklar <span className="badge">{yeniTaslaklar.length}</span></h2>
            {yeniTaslaklar.map((d) => (
              <Satir key={d.id} baslik={d.title || 'Başlıksız taslak'} rozet={['Taslak', 'is-new']}
                meta={`${categoryLabel(d.category)} · ${tarih(d.updated_at)}`} href={wikiHref.edit(d.id)}
                menu={[{ label: 'Düzenle', onClick: () => git(wikiHref.edit(d.id)) }, { label: 'Taslağı sil', danger: true, onClick: () => taslakSil(d, d.title || 'Başlıksız taslak') }]} />
            ))}
          </section>
        )}

        {WIKI_CATEGORIES.map((k) => {
          const liste = yayinda.filter((p) => p.category === k.key).sort(sirala);
          if (!liste.length) return null;
          return (
            <section className="wk-grup" key={k.key}>
              <h2>{k.label} <span className="badge">{liste.length}</span></h2>
              {liste.map((p, i) => {
                const d = taslakOf.get(p.id);
                return (
                  <Satir key={p.id} baslik={p.title} rozet={d ? ['Yayında · taslağı var', 'is-late'] : ['Yayında', 'is-ok']}
                    meta={`Son yayın: ${tarih(p.updated_at)}`} href={wikiHref.page(p.id)}
                    menu={[
                      { label: 'Düzenle', onClick: () => duzenle(p) },
                      i > 0 && { label: 'Yukarı taşı', onClick: () => tasi(p, -1) },
                      i < liste.length - 1 && { label: 'Aşağı taşı', onClick: () => tasi(p, 1) },
                      d && { label: 'Taslağı sil', danger: true, onClick: () => taslakSil(d, p.title) },
                      { label: 'Arşive al', danger: true, onClick: () => arsiv(p, true) },
                    ]} />
                );
              })}
            </section>
          );
        })}

        {arsivde.length > 0 && (
          <section className="wk-grup">
            <h2>Arşiv <span className="badge">{arsivde.length}</span></h2>
            {arsivde.map((p) => (
              <Satir key={p.id} baslik={p.title} rozet={['Arşiv', '']} meta={`${categoryLabel(p.category)} · Arşive alınma: ${tarih(p.archived_at)}`}
                menu={[{ label: 'Arşivden çıkar', onClick: () => arsiv(p, false) }]} />
            ))}
          </section>
        )}
      </Loaded>}
    </>
  );
}
