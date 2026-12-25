'use client';
/* Eğitim ZIP yedeği (yalnızca Yönetici ve Manager): programlar, bölümler, dersler, sorular (doğru cevaplarla), taslaklar ve
   fotoğraflar tarayıcıda toplanıp indirilir. Hiçbir şey sunucuya yazılmaz. Atamalar ve sonuçlar yedeğe girmez. */
import { supabase } from '../lib/supabase';
import { todayStr } from '../lib/util';
import { imagePaths } from '../lib/wiki/blocks';
import { buildEgitimExportFiles } from '../lib/egitim/export';
import { zipStore } from '../lib/wiki/zip';
import { fetchAll } from './data';
import { fotolariIndir } from './wikibackup';

// ZIP'i hazırlayıp indirir; herhangi bir hatada dosya üretilmez (hata fırlatılır).
export async function egitimYedekIndir() {
  const [programs, sections, subsections, questions, drafts] = await Promise.all([
    fetchAll(() => supabase.from('egitim_programs').select('*')),
    fetchAll(() => supabase.from('egitim_sections').select('*')),
    fetchAll(() => supabase.from('egitim_subsections').select('*')),
    fetchAll(() => supabase.from('egitim_questions').select('*')),
    fetchAll(() => supabase.from('egitim_drafts').select('*')),
  ]);
  const taslakBloklari = drafts.flatMap((d) => (Array.isArray(d.body && d.body.subsections) ? d.body.subsections : []).flatMap((s) => (Array.isArray(s.blocks) ? s.blocks : [])));
  const yollar = [...new Set([...subsections.flatMap((s) => imagePaths(s.blocks)), ...imagePaths(taslakBloklari)])];
  const photos = await fotolariIndir(yollar, 'egitim-foto');
  const zip = zipStore(buildEgitimExportFiles({ programs, sections, subsections, questions, drafts, photos, exportedAt: new Date().toISOString() }));
  const url = URL.createObjectURL(new Blob([zip], { type: 'application/zip' }));
  const a = document.createElement('a');
  a.href = url;
  a.download = `egitim-yedek-${todayStr()}.zip`;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 60000);
  return { program: programs.length, bolum: sections.length, soru: questions.length, taslak: drafts.length, foto: photos.size };
}
