'use client';
/* Eğitim personel ekranlarının ortak parçaları. */
import { supabase } from '../lib/supabase';
import { benim } from '../lib/egitim/api';
import { egitimHref } from '../lib/egitim/route';
import { Segmented } from './ui';

// Kişinin atamasını getirir; atama yoksa veya iptal edilmişse ekranlar bunu hata metniyle gösterir (RPC çağrıları atama kimliği ister).
export async function atamamiGetir() {
  const b = await benim({ db: supabase });
  if (!b) throw new Error('Size atanmış bir eğitim yok.');
  if (b.durum === 'iptal') throw new Error('Eğitim atamanız kapatıldı.');
  return b;
}

export const GeriBaglantisi = ({ href = egitimHref.home, children = 'Eğitimim' }) => (
  <a className="eg-geri" href={href}>← {children}</a>
);

// Sekme çubuğu: seçenekler [[anahtar, etiket], …]; anahtar egitimHref'te bir adrestir (home, atama, mentor, rapor)
export function EgitimSekmeleri({ aktif, secenekler }) {
  return (
    <div className="tabs">
      <Segmented label="Eğitim bölümleri" value={aktif} onChange={(k) => { window.location.hash = egitimHref[k]; }} options={secenekler} />
    </div>
  );
}
