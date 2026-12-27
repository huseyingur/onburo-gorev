import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { ozetReport } from '../lib/ozet/report.js';
import { buildPdf } from '../lib/pdf.js';

const o = {
  kapanis: { duty_date: '2026-12-26', shift: 'A', status: 'kapali', giver: 'Ayşe', giver_at: '2026-12-26T14:00:00Z', receiver: 'Ali', receiver_at: '2026-12-26T14:05:00Z', snapshot: { tasks: [{ title: 'X', reason: 'bekliyor' }] } },
  gorevler: [{ title: 'Geç', status: 'done', due_at: '2026-12-26T09:00:00Z', at: '2026-12-26T10:00:00Z', who: 'Ayşe' }, { title: 'İptal', status: 'cancelled', at: '2026-12-26T10:00:00Z', reason: 'gerek yok' }],
  kontroller: [{ tur: 'Voucher kontrolü', status: 'bekliyor', who: 'Ayşe' }, { tur: 'Kayıt belgesi kontrolü', status: 'onaylandi', who: 'Ali', decided_by: 'Can', decided_at: '2026-12-26T15:00:00Z' }],
  notlar: [], takipler: [], kanallar: [],
};

test('özet: sayılar, gecikme, onaylayan ve PDF', () => {
  const m = ozetReport(o);
  assert.deepEqual(m.summary.map(x => x[1]), [1, 1, 1, 1, 1]);
  const kontrol = m.sections.find(s => s.title === 'Kontroller');
  assert.match(kontrol.rows[1][3], /^Onaylayan: Can/);
  const font = f => readFileSync(new URL(`../public/fonts/${f}`, import.meta.url)).toString('base64');
  assert.ok(buildPdf(m, { normal: font('DejaVuSans.ttf'), bold: font('DejaVuSans-Bold.ttf') }).getNumberOfPages() >= 1);
});

test('özet: atlanan kontroller atlayanı ve sebebi gösterir', () => {
  const k = { ...o.kapanis, snapshot: { ...o.kapanis.snapshot, atlamalar: [{ tur: 'eksik', who: 'Can', sebep: 'liste gelmedi', at: '2026-12-26T13:00:00Z' }] } };
  const s = ozetReport({ ...o, kapanis: k }).sections.find(x => x.title === 'Atlanan kontroller');
  assert.deepEqual(s.rows[0].slice(0, 3), ['Eksik bilgi kontrolü', 'Can', 'liste gelmedi']);
  assert.equal(ozetReport(o).sections.find(x => x.title === 'Atlanan kontroller').rows.length, 0);
});
