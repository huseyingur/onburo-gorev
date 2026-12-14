// Gerçek dosya yolu: .xlsx -> readWorkbook/parsePms, .pdf -> pdfjs/readPdfText -> parseVoucher -> runCheck.
// Fixture'lar sentetiktir; gerçek acenta PDF'leri ve PMS raporu ile de denenmelidir.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { readWorkbook } from '../lib/shiftplan.js';
import { parsePms } from '../lib/checkin/pms.js';
import { readPdfText } from '../lib/checkin/read.js';
import { parseVoucher } from '../lib/checkin/vouchers.js';
import { runCheck } from '../lib/checkin/compare.js';
import { defaultSettings } from '../lib/checkin/defaults.js';

const buf = p => { const b = fs.readFileSync(new URL(p, import.meta.url)); return b.buffer.slice(b.byteOffset, b.byteOffset + b.byteLength); };

test('PMS Excel: başlık satırı bulunur, tarihler ISO, toplam satırı atlanır', async () => {
  const { rows } = parsePms(await readWorkbook(buf('./fixtures/pms.xlsx')));
  assert.equal(rows.length, 3);
  assert.deepEqual([rows[0].room_no, rows[0].arrival, rows[0].departure, rows[0].board, rows[0].total, rows[0].currency, rows[0].voucher], ['1205', '2026-12-05', '2026-12-07', 'UHD', 30240, 'TRY', 'IN260929b892e4f7']);
  assert.equal(rows[1].guests, 'ÇAĞLA ÖZTÜRK / ŞÜKRÜ ÖZTÜRK');
});

test('PDF -> metin -> voucher -> karşılaştırma (uçtan uca)', async () => {
  const file = new File([fs.readFileSync(new URL('./fixtures/cyprus.pdf', import.meta.url))], 'cyprus.pdf');
  const text = await readPdfText(file);
  const S = defaultSettings();
  const v = parseVoucher(text, S.concepts);
  assert.equal(v?.template, 'Cyprus Royal Tourism');
  assert.equal(v.rooms[0].konsept, 'UHD');
  assert.deepEqual([v.rooms[0].giris, v.rooms[0].cikis, v.rooms[0].toplam], ['2026-12-05', '2026-12-07', 30240]);
  const { rows: pms } = parsePms(await readWorkbook(buf('./fixtures/pms.xlsx')));
  const out = runCheck({ pms, settings: S, parse: t => parseVoucher(t, S.concepts), vouchers: [{ name: 'cyprus.pdf', text }] });
  const r = out.rows.find(x => x.voucher_no === 'IN260929b892e4f7');
  assert.equal(r.status, 'ok', JSON.stringify(r.diffs));
  assert.ok(out.rows.some(x => x.room_no === '1206' && x.kind === 'unmatched')); // voucher yüklenmedi
  assert.ok(!out.rows.some(x => x.room_no === '2201')); // BOOKING.COM hariç
});

test('PMS Excel: farklı başlık adları, ikinci sayfa, aşağıdaki başlık satırı', async () => {
  const sheets = await readWorkbook(buf('./fixtures/pms-alt.xlsx'));
  const { rows } = parsePms(sheets, { required: ['room', 'guests'] });
  assert.deepEqual(rows.map(r => r.room_no), ['512', '612']);
  assert.equal(rows[1].guests, 'AHMET GURSOY / AYSE GURSOY');
  assert.equal(rows[0].arrival, '2026-12-13');
  assert.equal(parsePms(sheets).rows.length, 2); // varsayılan zorunlu alanlar da (Giriş/Çıkış adıyla) bulunur
});

test('PMS Excel: başlık bulunamazsa dosyadaki başlıklar hata mesajında gösterilir', async () => {
  const sheets = await readWorkbook(buf('./fixtures/pms-bad.xlsx'));
  assert.throws(() => parsePms(sheets, { required: ['room', 'guests'] }), /Başlık satırı bulunamadı\. Gerekli sütunlar: Oda No, Misafirler\. Dosyada görülen başlıklar: Foo \| Bar \| Baz/);
});
