'use client';
/* Bilgi Merkezi ZIP yedeği: sayfalar, taslaklar ve fotoğraflar tarayıcıda toplanıp indirilir.
   Hiçbir şey sunucuya yazılmaz. Bildirimler ve sürüm geçmişi yedeğe girmez. */
import { supabase } from '../lib/supabase';
import { todayStr } from '../lib/util';
import { imagePaths } from '../lib/wiki/blocks';
import { MAX_BACKUP_BYTES, buildExportFiles } from '../lib/wiki/export';
import { zipStore } from '../lib/wiki/zip';
import { fetchAll } from './data';

const EN_COK_EZAMANLI = 4;
const mb = (bayt) => Math.round((bayt / (1024 * 1024)) * 10) / 10;

// Fotoğrafları en çok 4'er 4'er indirir. Başarısız olanların sayısını ve toplam boyutu izler; sınır aşılırsa indirmeyi keser.
export async function fotolariIndir(yollar, bucketAdi = 'wiki-foto') {
  const photos = new Map();
  const bos = [];
  let toplam = 0;
  const bucket = supabase.storage.from(bucketAdi);
  const adresler = new Map();
  for (let i = 0; i < yollar.length; i += 100) {
    const { data, error } = await bucket.createSignedUrls(yollar.slice(i, i + 100), 600);
    if (error) throw error;
    for (const r of data || []) if (r && r.signedUrl && !r.error) adresler.set(r.path, r.signedUrl);
  }
  const sira = yollar.slice();
  let kes = null;
  async function isci() {
    while (sira.length && !kes) {
      const yol = sira.shift();
      try {
        const url = adresler.get(yol);
        if (!url) throw new Error('adres yok');
        const r = await fetch(url);
        if (!r.ok) throw new Error(`HTTP ${r.status}`);
        const veri = new Uint8Array(await r.arrayBuffer());
        toplam += veri.length;
        if (toplam > MAX_BACKUP_BYTES) { kes = new Error(`Yedek tarayıcı belleğine sığmayacak kadar büyük (${mb(toplam)} MB; sınır ${mb(MAX_BACKUP_BYTES)} MB).`); return; }
        photos.set(yol, veri);
      } catch { bos.push(yol); }
    }
  }
  await Promise.all(Array.from({ length: Math.min(EN_COK_EZAMANLI, yollar.length) }, isci));
  if (kes) throw kes;
  if (bos.length) throw new Error(`Yedek tamamlanamadı: ${bos.length} fotoğraf indirilemedi.`);
  return photos;
}

// ZIP'i hazırlayıp indirir; herhangi bir hatada dosya üretilmez (hata fırlatılır).
export async function yedekIndir() {
  const [pages, drafts] = await Promise.all([
    fetchAll(() => supabase.from('wiki_pages').select('*')),
    fetchAll(() => supabase.from('wiki_drafts').select('*')),
  ]);
  const yollar = [...new Set([...pages, ...drafts].flatMap((k) => imagePaths(k.blocks)))];
  const photos = await fotolariIndir(yollar);
  const zip = zipStore(buildExportFiles({ pages, drafts, photos, exportedAt: new Date().toISOString() }));
  const url = URL.createObjectURL(new Blob([zip], { type: 'application/zip' }));
  const a = document.createElement('a');
  a.href = url;
  a.download = `bilgi-merkezi-yedek-${todayStr()}.zip`;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 60000);
  return { sayfa: pages.length, taslak: drafts.length, foto: photos.size };
}
