// ÖRNEK Resepsiyonist içeriğinden (resepsiyonist-ornek.json) SQL üretir: supabase/ornek/ornek_resepsiyonist.sql
// Kullanım (onburo/ içinde): node supabase/ornek/uret-sql.mjs
// Bu bir migration DEĞİLDİR; schema.sql'e ve test/sql/run.sh migration listesine girmez. Yalnızca test dalında deneme için.
import { readFileSync, writeFileSync } from 'node:fs';
import { fileURLToPath, pathToFileURL } from 'node:url';

const lit = (s) => {
  const m = String(s);
  if (m.includes('\0')) throw new Error('SQL metninde NUL karakteri olamaz.');
  return `'${m.replace(/'/g, "''")}'`;
};
const json = (v) => `${lit(JSON.stringify(v))}::jsonb`;
const satirlar = (liste) => liste.map((s) => `    (${s})`).join(',\n');

export function uretSql(ornek) {
  const bolumler = ornek.sections;
  const altlar = bolumler.flatMap((b) => b.subsections.map((a) => ({ ...a, section_id: b.id })));
  const sorular = altlar.flatMap((a) => a.questions.map((q) => ({ ...q, subsection_id: a.id })));
  const programId = ornek.id;

  const parcalar = [];
  parcalar.push(`-- !!! YALNIZCA TEST DALINDA ÇALIŞTIRIN !!!
-- Canlıda çalıştırmayın: Resepsiyonist pozisyonunun program yerini tutar. Silmek için Programlar ekranından programı arşivleyin.
--
-- ÖRNEK Resepsiyonist eğitim içeriği (${bolumler.length} bölüm, ${altlar.length} alt bölüm, ${sorular.length} soru). Otelin gerçek prosedürü veya kuralı değildir;
-- yalnızca ekranları denemek için genel hizmet ilkelerinden yazılmıştır. Gerçek içerik yönetim tarafından yazılacaktır.
-- Bu dosya migration değildir. migration_v70.sql uygulandıktan sonra, Supabase SQL Editor'de test dalında bir kez çalıştırılır.
-- Üretici: node supabase/ornek/uret-sql.mjs (kaynak: resepsiyonist-ornek.json). Elle düzenlemeyin.
-- İkinci çalıştırma zararsızdır (içerik varsa atlanır). Arşivlenen ÖRNEK program bu dosyayla geri gelmez.
`);
  parcalar.push(`do $ornek$
begin
  if exists (select 1 from public.egitim_programs where id = ${lit(programId)}) then
    raise notice 'ÖRNEK Resepsiyonist içeriği zaten var; atlandı.';
    return;
  end if;
  if exists (select 1 from public.egitim_programs where user_group = ${lit(ornek.group)} and archived_at is null) then
    raise exception 'Bu pozisyon için etkin bir program zaten var; ÖRNEK içerik eklenmedi. Önce o programı Programlar ekranından arşivleyin.';
  end if;

  insert into public.egitim_programs (id, user_group, name) values
${satirlar([[lit(programId), lit(ornek.group), lit(ornek.name)].join(', ')])};
`);
  if (bolumler.length) {
    parcalar.push(`  insert into public.egitim_sections (id, program_id, title, sort_order, target_days, test_size, published_at) values
${satirlar(bolumler.map((b) => [lit(b.id), lit(programId), lit(b.title), b.sort_order, b.target_days, b.test_size, 'now()'].join(', ')))};
`);
  }
  if (altlar.length) {
    parcalar.push(`  insert into public.egitim_subsections (id, section_id, title, sort_order, blocks) values
${satirlar(altlar.map((a) => [lit(a.id), lit(a.section_id), lit(a.title), a.sort_order, json(a.blocks)].join(', ')))};
`);
  }
  if (sorular.length) {
    parcalar.push(`  insert into public.egitim_questions (id, subsection_id, body, options, correct_option, test_only, sort_order) values
${satirlar(sorular.map((q) => [lit(q.id), lit(q.subsection_id), lit(q.text), json(q.options), lit(q.correct), q.test_only ? 'true' : 'false', q.sort_order].join(', ')))};
`);
  }
  parcalar.push(`end
$ornek$;
`);
  return parcalar.join('\n');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const dizin = fileURLToPath(new URL('.', import.meta.url));
  const ornek = JSON.parse(readFileSync(`${dizin}resepsiyonist-ornek.json`, 'utf8'));
  writeFileSync(`${dizin}ornek_resepsiyonist.sql`, uretSql(ornek));
  console.log('ornek_resepsiyonist.sql üretildi.');
}
