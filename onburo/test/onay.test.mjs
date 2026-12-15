import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { onaylayabilir } from '../lib/onay.js';
import { buildPdf } from '../lib/pdf.js';

const p = (id, role, user_group = role) => ({ id, role, user_group });
const rec = p('r', 'receptionist'), sup = p('s', 'supervisor'), man = p('m', 'admin', 'manager'), adm = p('a', 'admin'), adm2 = p('a2', 'admin');

test('onay: yalnızca üst seviye, kendi kontrolünü kimse onaylayamaz', () => {
  assert.ok(onaylayabilir(sup, [rec]));
  assert.ok(!onaylayabilir(rec, [p('r2', 'receptionist')]));
  assert.ok(!onaylayabilir(sup, [p('s2', 'supervisor')]));
  assert.ok(onaylayabilir(man, [sup, rec]));
  assert.ok(!onaylayabilir(man, [p('m2', 'admin', 'manager')]));
  assert.ok(onaylayabilir(adm, [man]));
  assert.ok(onaylayabilir(adm2, [adm]));
  assert.ok(!onaylayabilir(adm, [adm]));
});

test('PDF üretimi: Türkçe metin, uzun tablo birden çok sayfa', () => {
  const font = f => readFileSync(new URL(`../public/fonts/${f}`, import.meta.url)).toString('base64');
  const doc = buildPdf({ title: 'Kayıt Belgesi Kontrol Raporu', fileName: 'x.pdf', status: 'Onay bekliyor', meta: [['Kontrolü yapan', 'İpek Şahin']], summary: [['Toplam giriş', 80]],
    sections: [{ title: 'Odalar', head: ['Oda', 'İsim'], rows: Array.from({ length: 80 }, (_, i) => [String(i), 'ÇAĞLA ÖZ ığüşöç']), empty: '' }, { title: 'Boş', head: ['A'], rows: [], empty: 'Kayıt yok.' }] },
    { normal: font('DejaVuSans.ttf'), bold: font('DejaVuSans-Bold.ttf') });
  assert.ok(doc.getNumberOfPages() > 1);
  assert.ok(doc.output().startsWith('%PDF'));
});
