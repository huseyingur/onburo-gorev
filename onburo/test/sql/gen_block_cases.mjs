// test/fixtures/wiki-blocks.json örneklerini SQL denemelerine çevirir (run.sh çalıştırır).
// Aynı dosyayı JS tarafı (test/wiki-blocks.test.mjs) da okur; iki doğrulama aynı örneklerle sınanır.
import { readFileSync } from 'node:fs';

const cases = JSON.parse(readFileSync(new URL('../fixtures/wiki-blocks.json', import.meta.url), 'utf8'));

const dollar = (s) => {
  if (s.includes('$j$')) throw new Error('örnekte $j$ geçemez: ' + s.slice(0, 40));
  return `$j$${s}$j$`;
};

for (const c of cases) {
  console.log(`select tests.check(${dollar(c.ad)}, public.wiki_valid_blocks(${dollar(JSON.stringify(c.blocks))}::jsonb), ${c.ok ? 'true' : 'false'});`);
}
// JSON null değil, SQL NULL
console.log(`select tests.check('SQL NULL geçersiz', public.wiki_valid_blocks(null), false);`);
