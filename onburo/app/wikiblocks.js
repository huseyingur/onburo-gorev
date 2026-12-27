'use client';
/* Bilgi Merkezi blokları: ekranda çizim ve özel depodaki (wiki-foto) fotoğraflar için imzalı bağlantılar.
   Eğitim dersleri aynı blokları kullanır; fotoğrafları egitim-foto deposundadır (bucket parametresi). */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { imagePaths, safeVideoUrl } from '../lib/wiki/blocks';

const BOS = {};

/* { [yol]: imzalı adres }. Henüz sorulmamış yol listede yoktur (undefined = yükleniyor); alınamayan yol null'dır.
   Efekt yol listesinin metin anahtarına bağlıdır: her çizimde yeni dizi gelse de istek döngüsü olmaz. */
export function useSignedUrls(paths, bucket = 'wiki-foto') {
  const liste = (paths || []).join('|');
  const key = `${bucket}:${liste}`;
  const [state, setState] = useState({ key: '', urls: BOS });
  useEffect(() => {
    if (!liste) return undefined;
    let live = true;
    const list = liste.split('|');
    const bitti = (urls) => { if (live) setState({ key, urls }); };
    const bos = () => Object.fromEntries(list.map((p) => [p, null]));
    supabase.storage.from(bucket).createSignedUrls(list, 3600).then(({ data, error }) => {
      const urls = bos();
      if (!error) for (const r of data || []) if (r && r.signedUrl && !r.error) urls[r.path] = r.signedUrl;
      bitti(urls);
    }).catch(() => bitti(bos()));
    return () => { live = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);
  return state.key === key ? state.urls : BOS;
}

function Foto({ blok, url }) {
  const [bozuk, setBozuk] = useState(false);
  if (url === null || bozuk) return <p className="wk-yok" role="status">Fotoğraf yüklenemedi</p>;
  return (
    <figure className="wk-foto">
      {url
        // eslint-disable-next-line @next/next/no-img-element -- süreli (imzalı) depo adresi
        ? <img src={url} alt={blok.caption || ''} loading="lazy" onError={() => setBozuk(true)} />
        : <div className="skeleton wk-foto-bekle" role="status"><span className="sr">Fotoğraf yükleniyor…</span></div>}
      {blok.caption && <figcaption>{blok.caption}</figcaption>}
    </figure>
  );
}

function Video({ url }) {
  const href = safeVideoUrl(url); // yalnızca https://; başka her şey bağlantı olmaz
  if (!href) return null;
  let site = '';
  try { site = new URL(href).hostname; } catch { /* adres gösterilmez */ }
  return (
    <p className="wk-video">
      <a className="btn ghost" href={href} target="_blank" rel="noopener noreferrer">Videoyu aç</a>
      {site && <span className="meta"> {site}</span>}
    </p>
  );
}

function Blok({ blok, url }) {
  if (!blok || typeof blok !== 'object') return null;
  switch (blok.type) {
    case 'heading': return <h2 className="wk-h">{blok.text}</h2>;
    case 'text': return <p className="wk-p">{blok.text}</p>;
    case 'steps': return <ol className="wk-steps">{(blok.items || []).map((x, i) => <li key={i}>{x}</li>)}</ol>;
    case 'warning': return <div className="wk-warn" role="note"><b>Dikkat</b><p>{blok.text}</p></div>;
    case 'image': return <Foto blok={blok} url={url} />;
    case 'video': return <Video url={blok.url} />;
    default: return null;
  }
}

/* Sayfa içeriği: metin, başlık, numaralı adımlar, uyarı kutusu, fotoğraf, video bağlantısı */
export function Blocks({ blocks, bucket = 'wiki-foto' }) {
  const liste = Array.isArray(blocks) ? blocks : [];
  const urls = useSignedUrls(imagePaths(liste), bucket);
  return (
    <div className="wk-blocks">
      {liste.map((b, i) => <Blok key={i} blok={b} url={b && b.type === 'image' ? urls[b.path] : undefined} />)}
    </div>
  );
}
