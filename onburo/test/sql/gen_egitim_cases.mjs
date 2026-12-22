// test/fixtures/egitim-taslak.json örneklerini SQL denemelerine çevirir (run.sh çalıştırır).
// Aynı dosyayı JS tarafı (test/egitim-taslak.test.mjs) da okur; egitim_valid_taslak ile validateTaslak aynı örneklerle sınanır.
import { readFileSync } from 'node:fs';

const cases = JSON.parse(readFileSync(new URL('../fixtures/egitim-taslak.json', import.meta.url), 'utf8'));

const dollar = (s) => {
  if (s.includes('$j$')) throw new Error('örnekte $j$ geçemez: ' + s.slice(0, 40));
  return `$j$${s}$j$`;
};

for (const c of cases) {
  console.log(`select tests.check(${dollar('egitim_valid_taslak: ' + c.ad)}, public.egitim_valid_taslak(${dollar(JSON.stringify(c.taslak))}::jsonb), ${c.ok ? 'true' : 'false'});`);
}
// JSON null değil, SQL NULL
console.log(`select tests.check('egitim_valid_taslak: SQL NULL geçersiz', public.egitim_valid_taslak(null), false);`);
