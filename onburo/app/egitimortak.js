'use client';
/* Eğitim personel ekranlarının ortak parçaları. */
import { supabase } from '../lib/supabase';
import { benim } from '../lib/egitim/api';
import { egitimHref } from '../lib/egitim/route';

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
