import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { onaylayabilir } from '../lib/onay.js';
import { buildPdf } from '../lib/pdf.js';

const p = (id, role, user_group = role) => ({ id, role, user_group });
const rec = p('r', 'receptionist'), sup = p('s', 'supervisor'), man = p('m', 'admin', 'manager'), adm = p('a', 'admin'), adm2 = p('a2', 'admin');

test('onay: dört yönetim rolü onaylar, kendi kontrolünü yalnızca Yönetici', () => {
  const lead = p('l', 'supervisor', 'shift_leader');
  assert.ok(!onaylayabilir(rec, [p('r2', 'receptionist')]));
  for (const me of [lead, sup, man, adm]) assert.ok(onaylayabilir(me, [rec]), me.user_group);
  assert.ok(onaylayabilir(sup, [adm])); // Yöneticinin kontrolü
  assert.ok(onaylayabilir(lead, [p('l2', 'supervisor', 'shift_leader')]));
  assert.ok(!onaylayabilir(sup, [sup]));
  assert.ok(!onaylayabilir(man, [man]));
  assert.ok(onaylayabilir(adm, [adm]));
  assert.ok(onaylayabilir(adm2, [adm]));
});

test('PDF üretimi: Türkçe metin, uzun tablo birden çok sayfa', () => {
  const font = f => readFileSync(new URL(`../public/fonts/${f}`, import.meta.url)).toString('base64');
  const doc = buildPdf({ title: 'Kayıt Belgesi Kontrol Raporu', fileName: 'x.pdf', status: 'Onay bekliyor', meta: [['Kontrolü yapan', 'İpek Şahin']], summary: [['Toplam giriş', 80]],
    sections: [{ title: 'Odalar', head: ['Oda', 'İsim'], rows: Array.from({ length: 80 }, (_, i) => [String(i), 'ÇAĞLA ÖZ ığüşöç']), empty: '' }, { title: 'Boş', head: ['A'], rows: [], empty: 'Kayıt yok.' }] },
    { normal: font('DejaVuSans.ttf'), bold: font('DejaVuSans-Bold.ttf') });
  assert.ok(doc.getNumberOfPages() > 1);
  assert.ok(doc.output().startsWith('%PDF'));
});
