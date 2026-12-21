import test from 'node:test';
import assert from 'node:assert/strict';
import { parsePms } from '../lib/checkin/pms.js';

// readWorkbook() çıktısı biçimi: { cells: Map('satır:sütun' -> değer) }, hem satır hem sütun 1'den başlar
const sheetOf = (headers, rows) => {
  const cells = new Map();
  headers.forEach((h, i) => cells.set(`1:${i + 1}`, h));
  rows.forEach((r, ri) => r.forEach((v, i) => { if (v !== null && v !== undefined) cells.set(`${ri + 2}:${i + 1}`, v); }));
  return [{ name: 'S', cells }];
};

const HEAD = ['Oda No', 'Misafir Adı', 'Market', 'TC Kimlik No', 'Pasaport No', 'Kontak Telefonu', 'Rez Id'];

test('PMS okuyucu Market, TC, Pasaport, Rez Id sütunlarını okur', () => {
  const { rows } = parsePms(sheetOf(HEAD, [['715', 'TEST KISI', 'AGENCY', '***0X***', null, '***0X***', 97081321.0]]), { required: ['room', 'guests'] });
  assert.equal(rows[0].market, 'AGENCY');
  assert.equal(rows[0].tc, '***0X***');
  assert.equal(rows[0].passport, '');
  assert.equal(rows[0].phone, '***0X***');
  assert.equal(rows[0].rez_id, '97081321');
});

test('listede TC / Pasaport / Market sütunu yoksa alanlar undefined (boş değil)', () => {
  const { rows } = parsePms(sheetOf(['Oda No', 'Misafir Adı'], [['715', 'TEST KISI']]), { required: ['room', 'guests'] });
  assert.equal(rows[0].tc, undefined);
  assert.equal(rows[0].passport, undefined);
  assert.equal(rows[0].market, '');
});
