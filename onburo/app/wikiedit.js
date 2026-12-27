'use client';
/* Bilgi Merkezi düzenleyicisi: taslak (başlık, kategori, bloklar), fotoğraf yükleme, kaydetme ve yayınlama.
   Yalnızca yazarlar (Yönetici, Manager) açar; asıl yetki veritabanındadır (RLS). */
import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { compressJpeg } from '../lib/image';
import { WIKI_CATEGORIES } from '../lib/wiki/categories';
import { BLOCK_LIMITS, blockText, cleanBlocks, imagePaths, moveItem, newBlock, safeVideoUrl } from '../lib/wiki/blocks';
import { tarih } from '../lib/wiki/date';
import { publishDraft, saveDraft } from '../lib/wiki/draft';
import { wikiHref } from '../lib/wiki/route';
import { useLoad, Loaded, PageHead } from './data';
import { Empty, Field, Msg, ask, errText, toast } from './ui';
import { useSignedUrls } from './wikiblocks';

const CAKISMA = 'Bu taslak başka biri tarafından değiştirilmiş. Sayfayı yenileyip tekrar deneyin; yazdıklarınızı önce bir yere kopyalayın.';
export const BLOK_ADI = { text: 'Metin', heading: 'Başlık', steps: 'Adımlar', warning: 'Uyarı', image: 'Fotoğraf', video: 'Video' };
export const EKLE = ['text', 'heading', 'steps', 'warning', 'image', 'video'];

/* Düzenleyicideki bloklar, sıra değişince metin kutuları karışmasın diye geçici bir anahtar (_k) taşır; kaydederken atılır. */
let sayac = 0;
export const anahtarli = (b) => ({ ...b, _k: `b${++sayac}` });
export const sade = (blocks) => blocks.map(({ _k, ...b }) => b);
const goruntu = (f) => JSON.stringify({ category: f.category, title: f.title, blocks: sade(f.blocks) });

/* Kaydedilmemiş düzenleme, başka sayfaya gidilirken ekran kapandığı için burada tutulur; "ayrılma" iptal edilirse geri yüklenir. */
let bekleyen = null;

/* Yayından hemen sonra sayfa listesi yenilenirken "Sayfa bulunamadı" çıkmasın diye (wiki.js okur). */
let sonYayin = { id: null, at: 0 };
export const yeniYayinlandi = (id) => sonYayin.id === id && Date.now() - sonYayin.at < 15000;

export const dolu = (b) => (b.type === 'image' ? !!b.path : b.type === 'video' ? !!String(b.url || '').trim() : !!blockText(b).trim());

/* Fotoğrafı küçültüp özel depoya yükler; yeni dosya yolunu döner (hata fırlatır). Bilgi Merkezi ve Eğitim ortak kullanır. */
export async function fotoYukle(file, bucket = 'wiki-foto') {
  let blob;
  try { blob = await compressJpeg(file, 1600); } catch (e) {
    throw new Error(e && e.message === 'Fotoğraf çok büyük.' ? e.message : 'Fotoğraf okunamadı. JPEG veya PNG biçiminde bir fotoğraf seçin.');
  }
  const yol = `${crypto.randomUUID()}.jpg`;
  const { error } = await supabase.storage.from(bucket).upload(yol, blob, { contentType: 'image/jpeg' });
  if (error) throw error;
  return yol;
}

async function yukle(id) {
  const { data: taslak, error } = await supabase.from('wiki_drafts').select('id, page_id, category, title, blocks, updated_at').eq('id', id).maybeSingle();
  if (error) throw error;
  if (!taslak) return null;
  let yayin = null;
  if (taslak.page_id) {
    const { data: sayfa, error: e2 } = await supabase.from('wiki_pages').select('published_at').eq('id', taslak.page_id).maybeSingle();
    if (e2) throw e2;
    yayin = sayfa ? sayfa.published_at : null;
  }
  return { taslak, yayin };
}

export function Onizleme({ url }) {
  const [bozuk, setBozuk] = useState(false);
  if (url === null || bozuk) return <p className="wk-yok" role="status">Önizleme yüklenemedi</p>;
  if (!url) return <div className="skeleton wk-foto-bekle" role="status"><span className="sr">Fotoğraf yükleniyor…</span></div>;
  // eslint-disable-next-line @next/next/no-img-element -- süreli (imzalı) depo adresi
  return <img className="wk-ed-foto" src={url} alt="" onError={() => setBozuk(true)} />;
}

export function BlokKarti({ blok, i, son, urls, degistir, tasi, sil }) {
  const ad = BLOK_ADI[blok.type];
  const etiket = `${i + 1}. blok, ${ad}`;
  const videoHata = blok.type === 'video' && blok.url.trim() && !safeVideoUrl(blok.url.trim());
  return (
    <li className="wk-blok">
      <div className="wk-blok-ust">
        <b>{i + 1}. {ad}</b>
        <div className="wk-blok-kon">
          <button type="button" className="btn ghost sm" aria-label={`${i + 1}. bloğu yukarı taşı`} disabled={i === 0} onClick={() => tasi(i, -1)}>↑</button>
          <button type="button" className="btn ghost sm" aria-label={`${i + 1}. bloğu aşağı taşı`} disabled={i === son} onClick={() => tasi(i, 1)}>↓</button>
          <button type="button" className="btn danger sm" aria-label={`${i + 1}. bloğu sil`} onClick={() => sil(i)}>Sil</button>
        </div>
      </div>
      {(blok.type === 'text' || blok.type === 'warning') && (
        <textarea rows={4} aria-label={etiket} maxLength={BLOCK_LIMITS.text} value={blok.text} onChange={(e) => degistir(i, { text: e.target.value })} />
      )}
      {blok.type === 'heading' && (
        <input type="text" aria-label={etiket} maxLength={BLOCK_LIMITS.heading} value={blok.text} onChange={(e) => degistir(i, { text: e.target.value })} />
      )}
      {blok.type === 'steps' && (
        <>
          <textarea rows={5} aria-label={etiket} value={blok.items.join('\n')} onChange={(e) => degistir(i, { items: e.target.value.split('\n') })} />
          <p className="hint">Her satıra bir adım yazın; sayfada numaralanır.</p>
        </>
      )}
      {blok.type === 'image' && (
        <>
          <Onizleme url={urls[blok.path]} />
          <input type="text" aria-label={`${etiket}, açıklama (isteğe bağlı)`} placeholder="Açıklama (isteğe bağlı)" maxLength={BLOCK_LIMITS.caption} value={blok.caption || ''} onChange={(e) => degistir(i, { caption: e.target.value })} />
        </>
      )}
      {blok.type === 'video' && (
        <>
          <input type="text" inputMode="url" autoCapitalize="none" autoCorrect="off" aria-label={etiket} placeholder="https://…" maxLength={BLOCK_LIMITS.url} value={blok.url} onChange={(e) => degistir(i, { url: e.target.value })} />
          {videoHata && <p className="hint is-err" role="alert">Yalnızca https:// ile başlayan bağlantı yazın.</p>}
        </>
      )}
    </li>
  );
}

function Duzenleyici({ c, taslak, yayin }) {
  const id = taslak.id;
  const adres = wikiHref.edit(id);
  const geri = taslak.page_id ? wikiHref.page(taslak.page_id) : wikiHref.admin;
  const [bas] = useState(() => {
    if (bekleyen && bekleyen.id === id) return bekleyen;
    const form = { category: taslak.category, title: taslak.title, blocks: (Array.isArray(taslak.blocks) ? taslak.blocks : []).map(anahtarli) };
    return { form, updatedAt: taslak.updated_at, kayitli: goruntu(form) };
  });
  const [form, setForm] = useState(bas.form);
  const [updatedAt, setUpdatedAt] = useState(bas.updatedAt); // metin kalır: Date'e çevrilirse mikrosaniye kaybolur ve damga eşleşmez
  const [kayitli, setKayitli] = useState(bas.kayitli);
  const [hata, setHata] = useState('');
  const [busy, setBusy] = useState('');
  const [foto, setFoto] = useState(false);
  const dosya = useRef(null);
  const izin = useRef(false); // bilerek ayrılırken (Vazgeç, yayın) uyarı sorulmaz
  const kirli = goruntu(form) !== kayitli;
  const son = useRef({});
  useLayoutEffect(() => { son.current = { form, updatedAt, kayitli, kirli }; });
  const urls = useSignedUrls(imagePaths(form.blocks));

  useEffect(() => { bekleyen = null; }, []);

  /* Kaydedilmemiş değişiklikle ayrılma: yenileme / sekme kapama için beforeunload; menü ve geri tuşu için popstate + hashchange.
     Adres değişince önce popstate, sonra hashchange gelir; ekran ikisinin arasında değişip bu bileşen kapandığı için
     (dinleyicisi de gider) uyarı popstate'te, yakalama aşamasında verilir. Aynı gezinme için ikinci olay yinelenmez. */
  useEffect(() => {
    let sorulan = '';
    const oncesi = (e) => { if (son.current.kirli && !izin.current) { e.preventDefault(); e.returnValue = ''; } };
    const degisti = () => {
      const s = son.current;
      const hash = window.location.hash;
      if (!s.kirli || izin.current || hash.toLowerCase() === adres || hash === sorulan) return;
      sorulan = hash;
      bekleyen = { id, form: s.form, updatedAt: s.updatedAt, kayitli: s.kayitli };
      ask({ title: 'Kaydedilmemiş değişiklikler var', body: 'Bu sayfadan ayrılırsanız yazdıklarınız kaybolur.', confirm: 'Kaydetmeden ayrıl', cancel: 'Düzenlemeye dön', danger: true })
        .then((ayril) => { sorulan = ''; if (ayril) bekleyen = null; else window.location.hash = adres; });
    };
    window.addEventListener('beforeunload', oncesi);
    window.addEventListener('popstate', degisti, true);
    window.addEventListener('hashchange', degisti, true);
    return () => {
      window.removeEventListener('beforeunload', oncesi);
      window.removeEventListener('popstate', degisti, true);
      window.removeEventListener('hashchange', degisti, true);
    };
  }, [id, adres]);

  const alan = (patch) => setForm((f) => ({ ...f, ...patch }));
  const ekle = (blok) => setForm((f) => ({ ...f, blocks: [...f.blocks, anahtarli(blok)] }));
  const degistir = (i, patch) => setForm((f) => ({ ...f, blocks: f.blocks.map((b, j) => (j === i ? { ...b, ...patch } : b)) }));
  const tasi = (i, yon) => setForm((f) => ({ ...f, blocks: moveItem(f.blocks, i, yon) }));
  async function sil(i) {
    const b = form.blocks[i];
    if (dolu(b) && !(await ask({ title: `${i + 1}. blok silinsin mi?`, body: 'Bu blokta yazılanlar kaybolur.', confirm: 'Sil', danger: true }))) return;
    setForm((f) => ({ ...f, blocks: f.blocks.filter((x) => x._k !== b._k) }));
  }

  async function fotoEkle(file) {
    if (!file) return;
    setHata('');
    setFoto(true);
    try {
      ekle({ type: 'image', path: await fotoYukle(file), caption: '' });
    } catch (e) { setHata(errText(e)); } finally { setFoto(false); }
  }

  // Başarıda yeni damgayı, olmazsa null döner (iletiyi kendisi gösterir).
  async function kaydet() {
    setHata('');
    const f = son.current.form;
    const s = await saveDraft({ db: supabase, id, fields: { category: f.category, title: f.title, blocks: sade(f.blocks) }, expectedUpdatedAt: son.current.updatedAt });
    if (!s.ok) { setHata(s.kind === 'conflict' ? CAKISMA : s.kind === 'invalid' ? s.error : errText(s.error)); return null; }
    setUpdatedAt(s.updatedAt);
    setKayitli(goruntu(f));
    return s.updatedAt;
  }

  async function kaydetDugmesi() {
    if (busy) return;
    setBusy('kaydet');
    try { if (await kaydet()) toast('Taslak kaydedildi'); } finally { setBusy(''); }
  }

  async function yayinla() {
    if (busy) return;
    setHata('');
    if (!form.title.trim()) { setHata('Başlık yazın.'); return; }
    if (cleanBlocks(sade(form.blocks)).length === 0) { setHata('Sayfaya en az bir dolu blok ekleyin.'); return; }
    setBusy('yayinla');
    try {
      let damga = updatedAt;
      if (kirli) { damga = await kaydet(); if (!damga) return; }
      if (!(await ask({ title: 'Yayınlansın mı?', body: 'Personel hemen görecek.', confirm: 'Yayınla' }))) return;
      const s = await publishDraft({ db: supabase, id, expectedUpdatedAt: damga });
      if (!s.ok) { setHata(errText(s.error)); return; }
      izin.current = true;
      bekleyen = null;
      sonYayin = { id: s.pageId, at: Date.now() };
      c.bump();
      toast('Yayınlandı');
      window.location.hash = wikiHref.page(s.pageId);
    } finally { setBusy(''); }
  }

  async function vazgec() {
    if (busy) return;
    if (kirli && !(await ask({ title: 'Değişiklikler atılsın mı?', body: 'Kaydedilmemiş değişiklikler kaybolur. Daha önce kaydettiğiniz taslak silinmez.', confirm: 'Değişiklikleri at', cancel: 'Düzenlemeye dön', danger: true }))) return;
    izin.current = true;
    window.location.hash = geri;
  }

  const durum = yayin ? `Yayında · son yayın: ${tarih(yayin)}` : 'Yayında değil';
  const mesgul = !!busy || foto;
  return (
    <div className="wk-ed">
      <PageHead page="wiki" title={taslak.page_id ? 'Sayfayı düzenle' : 'Yeni sayfa'} sub={`${durum}${kirli ? ' · Kaydedilmemiş değişiklik var' : ''}`}>
        <button type="button" className="btn ghost" disabled={!!busy} onClick={vazgec}>Vazgeç</button>
        <button type="button" className="btn ghost" disabled={mesgul} onClick={kaydetDugmesi}>{busy === 'kaydet' ? 'Kaydediliyor…' : 'Taslak kaydet'}</button>
        <button type="button" className="btn" disabled={mesgul} onClick={yayinla}>{busy === 'yayinla' ? 'Yayınlanıyor…' : 'Yayınla'}</button>
      </PageHead>
      <Msg>{hata}</Msg>
      <div className="wk-ed-alanlar">
        <Field label="Başlık" required>
          <input type="text" maxLength={120} value={form.title} onChange={(e) => alan({ title: e.target.value })} />
        </Field>
        <Field label="Kategori">
          <select value={form.category} onChange={(e) => alan({ category: e.target.value })}>
            {WIKI_CATEGORIES.map((k) => <option key={k.key} value={k.key}>{k.one}</option>)}
          </select>
        </Field>
      </div>
      {form.blocks.length === 0
        ? <p className="wk-yok">Henüz blok yok. Aşağıdan ekleyin.</p>
        : (
          <ol className="wk-bloklar">
            {form.blocks.map((b, i) => <BlokKarti key={b._k} blok={b} i={i} son={form.blocks.length - 1} urls={urls} degistir={degistir} tasi={tasi} sil={sil} />)}
          </ol>
        )}
      <div className="wk-ekle" role="group" aria-label="Blok ekle">
        <span className="meta">Ekle:</span>
        {EKLE.map((t) => (t === 'image'
          ? <button key={t} type="button" className="btn ghost sm" disabled={mesgul} onClick={() => dosya.current && dosya.current.click()}>{foto ? 'Yükleniyor…' : '+ Fotoğraf'}</button>
          : <button key={t} type="button" className="btn ghost sm" onClick={() => ekle(newBlock(t))}>+ {BLOK_ADI[t]}</button>))}
        <input ref={dosya} type="file" accept="image/*" hidden onChange={(e) => { const d = e.target.files && e.target.files[0]; e.target.value = ''; fotoEkle(d); }} />
      </div>
    </div>
  );
}

export default function WikiEdit({ c, id }) {
  const s = useLoad(() => yukle(id), 0, [id], null); // sürüm sabit: canlı güncellemeler yazılanları ezmesin
  return (
    <>
      {s.loading && <PageHead page="wiki" />}
      <Loaded s={s}>
        {s.data
          ? <Duzenleyici key={id} c={c} taslak={s.data.taslak} yayin={s.data.yayin} />
          : (
            <>
              <PageHead page="wiki" />
              <Empty title="Taslak bulunamadı" action={<a className="btn" href={wikiHref.admin}>Yönetim listesi</a>}>
                Başka biri yayınlamış veya silmiş olabilir.
              </Empty>
            </>
          )}
      </Loaded>
    </>
  );
}
