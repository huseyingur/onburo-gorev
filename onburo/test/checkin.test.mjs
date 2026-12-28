// Çalıştırma: cd onburo && node --test test/checkin.test.mjs
// Not: Gerçek voucher PDF'leri repoya eklenince (bkz. CHECKIN_FIXTURES) beklenen değerler onlarla da doğrulanmalı.
import test from 'node:test';
import assert from 'node:assert/strict';
import { norm, key, nameKey, num, ratio } from '../lib/checkin/text.js';
import { parseVoucher } from '../lib/checkin/vouchers.js';
import { compare, runCheck } from '../lib/checkin/compare.js';
import { defaultSettings, DEFAULT_CONCEPTS } from '../lib/checkin/defaults.js';

const S = defaultSettings();
const parse = text => parseVoucher(text, S.concepts);

const CYPRUS = `OTEL VOUCHER
Voucher No: IN260929b892e4f7
Oda Tipi Residence Deluxe 1 + 1
Giriş Tarihi 05-12-2026
Çıkış Tarihi 07-12-2026
Gece Sayısı 2
Konsept Ultra Her Şey Dahil
ADT (Bay) ORHAN GULELEL 01/01/1970
ADT (Bayan) FATMANA GULEL 02/02/1972
TOPLAM: 30240.00 TRY`;

const MTS = `REZERVASYON FORMU
Ref.No : 117012171
Voucher No : 598668
Giriş Tarihi :
ORHAN BEY
05.08.2026
Çıkış Tarihi : 09.08.2026
Toplam Geceleme : 4
1 RESIDENCE FAMILY 2+1 2+0+0 Ultra Her Şey Dahil
1. ADL AHMET DEMIR 1,0.Flight
2. ADL AYSE DEMIR 1,0.Flight
3. ADL MEHMET KAYA 1,0.Flight
4. ADL FATMA KAYA 1,0.Flight`;

const TOURPLUS = `HOTEL RESERVATION FORM
Voucher Nr: 53901433
Tarih : 01/08/2026
Selling Date 01/08/2026
Mrs AYSE YILMAZ W61551 Y 40
Mr ALI YILMAZ W61552 Y 42
Mr CAN YILMAZ W61553 Y 19
(RESIDENCE 1+1) (DOUBLE) ULTRA ALL INCLUSIVE
05/08/2026 08/08/2026`;

const PENINSULA = `OTEL REZERVASYON FİŞİ
Voucher No: 1001258
Satış Tarihi: 02/08/2026
Mrs EBRU ONER 40
Mr SELIM ONER 41
(RESIDENCE STUDIO) (TWIN) ULTRA HER ŞEY DAHİL
05/08/2026 12/08/2026`;

const CB = `OTEL REZERVASYON FİŞİ
Voucher No: 30237099
Toplam Pax : 3
Mr JOHN SMITH 40
Mrs JANE SMITH 38
Chd TOM SMITH 17/08/2022
(RESIDENCE 1+1) (DOUBLE) ALL INCLUSIVE
06/08/2026 11/08/2026
Toplam Pax : 3
Mr PAUL BROWN 45
Mrs ANN BROWN 44
Chd EVE BROWN 01/03/2021
(RESIDENCE 1+1) (DOUBLE) ALL INCLUSIVE
06/08/2026 11/08/2026
Toplam Pax : 3
Mr LUKE GREEN 33
Mrs MIA GREEN 31
Inf SAM GREEN 05/05/2026
(RESIDENCE 1+0) (DOUBLE) ALL INCLUSIVE
06/08/2026 11/08/2026`;

const MAP = [];

test('metin normalleştirme', () => {
  assert.equal(norm(' İıŞşĞğÜüÖöÇç '), 'IISSGGUUOOCC');
  assert.equal(key('Residence Deluxe 1 + 1'), key('RESIDENCE DELUXE (1+1)'));
  assert.equal(nameKey('Bay Orhan GÜLELEL'), nameKey('GULELEL ORHAN'));
  assert.equal(nameKey('Ali-Veli Kaya'), 'ALI KAYA VELI');
  assert.equal(num('30.240,50'), 30240.5); assert.equal(num('30,240.50'), 30240.5); assert.equal(num('30240,5'), 30240.5);
});

test('benzerlik oranı difflib ile uyumlu', () => {
  assert.equal(ratio('', ''), 1);
  assert.ok(Math.abs(ratio('ABCDEF', 'FEDCBA') - 2 / 12) < 1e-12);
  assert.ok(Math.abs(ratio('ORHAN GULEL', 'ORHAN GULELEL') - 22 / 24) < 1e-12);
});

test('Cyprus Royal', () => {
  const v = parse(CYPRUS), r = v.rooms[0];
  assert.deepEqual(v.keys, ['IN260929b892e4f7']);
  assert.equal(r.oda, 'Residence Deluxe 1 + 1');
  assert.equal(r.konsept, 'UHD');
  assert.deepEqual([r.giris, r.cikis, r.gece], ['2026-12-05', '2026-12-07', 2]);
  assert.equal(r.guests.ADT.length, 2);
  assert.deepEqual([r.toplam, r.para], [30240, 'TRY']);
});

test('MTS Tur: Ref.No anahtar, giriş tarihi alt satıra kaymış', () => {
  const v = parse(MTS), r = v.rooms[0];
  assert.deepEqual(v.keys, ['117012171', '598668']);
  assert.equal(r.oda, 'RESIDENCE FAMILY 2+1');
  assert.equal(r.konsept, 'UHD');
  assert.deepEqual([r.giris, r.cikis, r.gece], ['2026-08-05', '2026-08-09', 4]);
  assert.equal(r.guests.ADT.length, 4);
  assert.equal(r.toplam, null);
});

test('TourPlus: tarihler sıralı ayıklanır, isimden rakam ve Y atılır', () => {
  const r = parse(TOURPLUS).rooms[0];
  assert.deepEqual(parse(TOURPLUS).keys, ['53901433']);
  assert.equal(r.oda, 'RESIDENCE 1+1');
  assert.equal(r.konsept, 'UHD');
  assert.deepEqual([r.giris, r.cikis], ['2026-08-05', '2026-08-08']);
  assert.deepEqual(r.guests.ADT, ['AYSE YILMAZ', 'ALI YILMAZ', 'CAN YILMAZ']);
});

test('Peninsula', () => {
  const r = parse(PENINSULA).rooms[0];
  assert.equal(r.oda, 'RESIDENCE STUDIO');
  assert.equal(r.konsept, 'UHD');
  assert.deepEqual([r.giris, r.cikis], ['2026-08-05', '2026-08-12']);
  assert.deepEqual(r.guests.ADT, ['EBRU ONER', 'SELIM ONER']);
});

test('CB Travel: üç oda, çocuk ve bebek doğum tarihi tarihe karışmaz', () => {
  const v = parse(CB);
  assert.deepEqual(v.keys, ['30237099']);
  assert.equal(v.rooms.length, 3);
  assert.deepEqual(v.rooms.map(r => r.oda), ['RESIDENCE 1+1', 'RESIDENCE 1+1', 'RESIDENCE 1+0']);
  assert.ok(v.rooms.every(r => r.konsept === 'AI' && r.giris === '2026-08-06' && r.cikis === '2026-08-11'));
  assert.deepEqual(v.rooms.map(r => [r.guests.ADT.length, r.guests.CHD.length, r.guests.INF.length]), [[2, 1, 0], [2, 1, 0], [2, 0, 1]]);
});

test('tanınmayan format null döner', () => assert.equal(parse('Merhaba dünya'), null));

const pmsRow = o => ({
  line: 2, room_no: '1205', agency: 'CYPRUS ROYAL', guests: 'ORHAN GULELEL / FATMANA GULEL', arrival: '2026-12-05', departure: '2026-12-07',
  room_type: 'RESIDENCE DELUXE 1+1', given_room_type: 'RESIDENCE DELUXE 1+1', board: 'UHD', nights: 2, adults: 2, chd1: 0, chd2: 0, infants: 0,
  price: 15120, currency: 'TRY', total: 30240, voucher: 'IN260929b892e4f7', ...o
});

test('uyumlu kayıt ✅; isim sırası, unvan ve Türkçe karakter hata üretmez', () => {
  const v = parse(CYPRUS.replace('ORHAN GULELEL', 'GULELEL Orhan')).rooms[0];
  const c = compare(v, pmsRow(), MAP);
  assert.deepEqual(c.errs, []); assert.deepEqual(c.warns, []);
});

test('alan hataları: tarih, gece, konsept, yetişkin, fiyat', () => {
  const v = parse(CYPRUS).rooms[0];
  const c = compare(v, pmsRow({ arrival: '2026-12-06', nights: 1, board: 'BB', adults: 1, chd1: 1, total: 30000 }), MAP);
  assert.deepEqual([...new Set(c.errs.map(e => e.field))].sort(), ['Konsept', 'Fiyat', 'Gece', 'Giriş', 'Yetişkin', 'Çocuk+Bebek'].sort());
  assert.ok(c.errs.some(e => e.text === 'Giriş: voucher 2026-12-05 / PMS 2026-12-06'));
  assert.ok(c.errs.some(e => e.text === 'Fiyat: voucher 30240.00 TRY / PMS 30000.00 TRY'));
});

test('fiyat toleransı 0.5 ve para birimi', () => {
  const v = parse(CYPRUS).rooms[0];
  assert.equal(compare(v, pmsRow({ total: 30240.4 }), MAP).errs.length, 0);
  assert.equal(compare(v, pmsRow({ currency: 'EUR' }), MAP).errs.length, 1);
});

test('isim: benzer -> uyarı, olmayan -> hata, artan PMS ismi -> hata', () => {
  const v = parse(CYPRUS).rooms[0];
  const c = compare(v, pmsRow({ guests: 'ORHAN GULEL / FATMANA GULEL / EXTRA PERSON' }), MAP);
  assert.ok(c.warns.some(w => w.text === 'İsim benzer: voucher ORHAN GULELEL / PMS ORHAN GULEL'));
  assert.ok(c.errs.some(e => e.text === "İsim voucher'da yok: EXTRA PERSON"));
  const d = compare(v, pmsRow({ guests: 'ZEKI MURAT / FATMANA GULEL' }), MAP);
  assert.ok(d.errs.some(e => e.text === "İsim PMS'te yok: ORHAN GULELEL"));
  assert.ok(d.errs.some(e => e.text === "İsim voucher'da yok: ZEKI MURAT"));
});

test('okunamayan zorunlu alan uyarı üretir, sessiz geçilmez', () => {
  const v = parse(CYPRUS).rooms[0]; v.konsept = null; v.giris = null;
  const c = compare(v, pmsRow(), MAP);
  assert.deepEqual(c.errs, []);
  assert.deepEqual(c.warns.map(w => w.text), ["Voucher'dan okunamadı: konsept, giriş"]);
});

test('runCheck: eşleme, çok odalı voucher, eşleşmeyenler, hariç acentalar', () => {
  const cbRow = (room_no, guests, rt) => pmsRow({
    room_no, guests, room_type: rt, given_room_type: rt, agency: 'CB TRAVEL', voucher: '30237099', arrival: '2026-08-06', departure: '2026-08-11',
    nights: 5, board: 'AI', adults: 2, chd1: 1, total: 0, price: 0, currency: 'EUR'
  });
  const pms = [
    pmsRow(), // Cyprus ✅
    cbRow('A-08-137', 'PAUL BROWN / ANN BROWN / EVE BROWN', 'RESIDENCE DELUXE 1+1'),
    cbRow('A-08-138', 'JOHN SMITH / JANE SMITH / TOM SMITH', 'RESIDENCE DELUXE 1+1'),
    { ...cbRow('1301', 'LUKE GREEN / MIA GREEN / SAM GREEN', 'RESIDENCE STUDIO 1+0'), chd1: 0, infants: 1 },
    pmsRow({ room_no: '2201', agency: 'BOOKING.COM', voucher: '', guests: 'X Y' }), // hariç
    pmsRow({ room_no: '2202', agency: 'ACME TOUR', voucher: '777', guests: 'Q W' }) // voucher yüklenmedi
  ];
  const { rows, summary } = runCheck({
    pms, parse, settings: { ...S, roomMap: ['RESIDENCE 1+1|RESIDENCE DELUXE 1+1', 'RESIDENCE 1+0|RESIDENCE STUDIO 1+0'].map(x => x.split('|')).map(([v, p]) => ({ acente: '', voucher_key: v.replace(/[^A-Z0-9]/g, ''), pms_codes: [p] })) },
    vouchers: [{ name: 'cy.pdf', text: CYPRUS }, { name: 'cb.pdf', text: CB }, { name: 'x.pdf', text: 'tanınmaz' }, { name: 'bad.pdf', error: 'bozuk' }, { name: 'mts.pdf', text: MTS }]
  });
  const cy = rows.find(r => r.voucher_no === 'IN260929b892e4f7');
  assert.equal(cy.status, 'ok');
  const cb = rows.filter(r => r.voucher_no === '30237099');
  assert.equal(cb.length, 3);
  assert.deepEqual(cb.map(r => r.room_no).sort(), ['1301', 'A-08-137', 'A-08-138']);
  assert.ok(cb.every(r => r.status === 'ok'), JSON.stringify(cb.map(r => r.diffs)));
  assert.ok(rows.some(r => r.voucher_no === 'x.pdf' && r.diffs[0].text === 'Voucher formatı tanınmadı' && r.status === 'err'));
  assert.ok(rows.some(r => r.voucher_no === 'bad.pdf' && r.diffs[0].text === 'PDF okunamadı (bozuk)'));
  assert.ok(rows.some(r => r.voucher_no === '117012171' && r.diffs[0].text === 'PMS raporunda bu voucher no yok'));
  assert.ok(rows.some(r => r.room_no === '2202' && r.status === 'warn' && r.kind === 'unmatched'));
  assert.deepEqual(rows.filter(r => r.notInPms).map(r => r.voucher_no), ['117012171']); // okunamayan dosya ve voucher'sız PMS satırı listeye girmez
  const liste = voucherReport({ date: '2026-08-06', now: '', summary, rows }).sections[0];
  assert.equal(liste.title, 'PMS’te olmayan voucherlar (1)');
  assert.equal(liste.rows[0][2], '117012171');
  assert.ok(!rows.some(r => r.room_no === '2201'));
  assert.deepEqual(summary, { total: rows.length, ok: 4, warn: 1, err: 3 });
});

test('voucherda PMS’ten fazla oda ve PMS’te fazla satır ❌', () => {
  const one = pmsRow({ voucher: '30237099', agency: 'CB', guests: 'JOHN SMITH / JANE SMITH / TOM SMITH', room_type: 'RESIDENCE 1+1', arrival: '2026-08-06', departure: '2026-08-11', nights: 5, board: 'AI', chd1: 1, total: 0, currency: 'EUR' });
  const r1 = runCheck({ pms: [one], parse, settings: S, vouchers: [{ name: 'cb', text: CB }] });
  assert.equal(r1.rows.filter(r => r.diffs.some(d => d.text.startsWith("PMS'te karşılığı yok"))).length, 2);
  const two = [pmsRow(), pmsRow({ room_no: '1206', guests: 'AA BB' })];
  const r2 = runCheck({ pms: two, parse, settings: S, vouchers: [{ name: 'cy', text: CYPRUS }] });
  assert.ok(r2.rows.some(r => r.room_no === '1206' && r.status === 'err' && r.diffs[0].text === "PMS'te var, voucher'da yok (AA BB)"));
});

test('NO NAME yer tutucusu hata üretmez; gerçek isim yine kontrol edilir', () => {
  const v = parse(CYPRUS).rooms[0]; v.guests.ADT = ['ENGIN OZGENC', 'NO NAME'];
  const c = compare(v, pmsRow({ guests: 'ENGIN  OZGENC / SEMIHA OZGENC' }), MAP);
  assert.deepEqual(c.errs.filter(e => e.field === 'İsim'), []);
  assert.deepEqual(c.warns, []);
  v.guests.ADT = ['ZEKI MURAT', 'NO NAME'];
  const d = compare(v, pmsRow({ guests: 'ENGIN OZGENC / SEMIHA OZGENC' }), MAP);
  assert.ok(d.errs.some(e => e.text === "İsim PMS'te yok: ZEKI MURAT"));
});

test('varsayılan konsept sırası: ULTRA ALL INCLUSIVE, ALL INCLUSIVE’den önce', () => {
  assert.deepEqual(DEFAULT_CONCEPTS.map(c => c.pms_code), ['UHD', 'UHD', 'AI', 'AI']);
});

import { voucherReport } from '../lib/checkin/report.js';
test('PDF rapor modeli: özet, onay bilgisi, kapsam', () => {
  const rows = [
    { kind: 'match', status: 'err', room_no: '1205', voucher_no: 'IN1', guests: 'ÇAĞLA ÖZ', track: 'duzeltildi', diffs: [{ text: 'Giriş farklı' }] },
    { kind: 'match', status: 'ok', room_no: '1206', voucher_no: 'IN2', guests: 'ALI', diffs: [] },
    { kind: 'unmatched', status: 'warn', room_no: '9', voucher_no: '(yok)', guests: 'X', diffs: [{ text: 'Voucher yüklenmedi (X)' }] }
  ];
  const opts = { date: '2026-12-05', now: '09.12.2026 10:00', summary: { total: 3, ok: 1, warn: 1, err: 1 }, rows, who: 'İpek Şahin' };
  const m = voucherReport(opts);
  assert.deepEqual(m.summary.map(x => x[1]), [3, 1, 1, 1, 1]);
  assert.equal(m.status, 'Onaya gönderilmedi');
  assert.equal(m.fileName, 'voucher-kontrol-2026-12-05.pdf');
  assert.equal(m.sections[0].rows.length, 1);
  assert.equal(voucherReport({ ...opts, mode: 'all' }).sections[0].rows.length, 2);
  assert.ok(m.meta.some(([k, v]) => k === 'Kontrolü yapan' && v === 'İpek Şahin'));
});

test('oda tipi eşleştirme: bir ifade birden fazla PMS kodu', () => {
  const map = [{ acente: 'MTS Tur', voucher_key: 'SUPERIORROOM', pms_codes: ['SFR', 'SFRS', 'STW', 'STRP'] }];
  const v = { oda: 'SUPERIOR ROOM', konsept: 'UHD', giris: null, cikis: null, gece: null, toplam: null, guests: { ADT: [], CHD: [], INF: [] } };
  const run = (room_type, board = 'UHD', m = map) => compare(v, { room_type, board, guests: 'A B', adults: 0, chd1: 0, chd2: 0, infants: 0 }, m, 'MTS Tur');
  const room = c => c.errs.filter(e => e.field === 'Oda tipi').length;
  assert.equal(room(run('STRP')), 0);
  assert.equal(room(run('CDK')), 1);
  assert.equal(run('SFR', 'UHD', []).unknownRoom, 'SUPERIOR ROOM');
  assert.ok(run('').warns.some(w => w.field === 'Oda tipi'));
  v.konsept = 'HB';
  assert.equal(run('SFR', 'HB+').errs.filter(e => e.field === 'Konsept').length, 1);
});

test('PMS oda tipi tam ad olarak gelirse koda çevrilip eşleştirilir', () => {
  const map = [{ acente: 'MTS Tur', voucher_key: 'SUPERIORROOM', pms_codes: ['SFR', 'SFRS', 'STW', 'STRP'] }];
  const v = { oda: 'SUPERIOR ROOM', konsept: 'UHD', giris: null, cikis: null, gece: null, toplam: null, guests: { ADT: [], CHD: [], INF: [] } };
  const run = room_type => compare(v, { room_type, board: 'UHD', guests: 'A B', adults: 0, chd1: 0, chd2: 0, infants: 0 }, map, 'MTS Tur');
  const hata = c => c.errs.filter(e => e.field === 'Oda tipi').length;
  assert.equal(hata(run('SUPERIOR TWIN ROOM')), 0);
  assert.equal(hata(run('SUPERIOR FRENCH + SINGLE ROOM')), 0);
  assert.equal(hata(run('CORNER DELUXE ROOM')), 1);
  assert.equal(hata(run('JUNIOR SUITE')), 1);
});

test('Booking.com (otel voucher) ve DE-BASE Tour biçimleri okunur', async () => {
  const { parseVoucher } = await import('../lib/checkin/vouchers.js');
  const C = [{ voucher_key: 'ULTRAHERSEYDAHIL', pms_code: 'UHD' }, { voucher_key: 'ULTRAALLINCLUSIVE', pms_code: 'UHD' }];
  const b = parseVoucher(['Voucher', 'Misafir: Ali VELİ', 'Giriş Tarihi : 26 Ara 2026 14:00', 'Çıkış Tarihi : 28 Ara 2026 12:00', 'Folyo Toplamı : 0 €', 'Genel Toplam : 578,88 €', 'Rezervasyon numarası: 6710702891.6697874073', 'Acente: Booking.com',
    'İsim : Superior Room - Ultra All Inclusive - 1 Occupancy Ara Toplam : 578,88 €', 'Konaklama Türü : Ultra her şey dahil', 'Tarih Oda Tipi Konaklama Türü Yetişkin Çocuk Fiyat',
    '26/12/2026 Superior Room - B2C OTA Ultra her şey dahil 2 0 289,44 €', '27/12/2026 Superior Room - B2C OTA Ultra her şey dahil 2 0 289,44 €', 'Misafirler', 'Ad: Ali Soyad: VELİ'].join('\n'), C);
  assert.equal(b.template, 'Booking.com'); assert.deepEqual(b.keys.slice(0, 2), ['6710702891', '6710702891.6697874073']);
  const r = b.rooms[0];
  assert.deepEqual([r.oda, r.giris, r.cikis, r.gece, r.toplam, r.para, r.konsept], ['Superior Room', '2026-12-26', '2026-12-28', 2, 578.88, 'EUR', 'UHD']);
  assert.deepEqual(r.guests.ADT, ['Ali VELİ', 'NO NAME']); // 2 yetişkin, tek isim
  const d = parseVoucher(['DE-BASE TOUR LTD', 'OTEL REZERVASYON FİŞİ', 'Voucher No: C2IJM-DEBASE', 'Tarih : 23/12/2026', '1. Giriş Tarihi :26/12/2026 Oda Sayısı :1 Yetişkin : 2', 'Çıkış Tarihi : 29/12/2026 Oda : DBL (DOUBLE)',
    'Oda Tipi : RESDE (RESIDENCE DELUXE (1+1)***)', 'Pansiyon :UAI (ULTRA ALL INCLUSIVE) Toplam Pax : 2', 'Mr AKGUEN BESIM XXX XX', 'Mrs AKGUEN SILVE XXX XX'].join('\n'), C);
  assert.equal(d.template, 'DE-BASE Tour'); assert.deepEqual(d.keys, ['C2IJM-DEBASE', 'C2IJM']);
  assert.deepEqual([d.rooms[0].oda, d.rooms[0].giris, d.rooms[0].cikis, d.rooms[0].konsept], ['RESIDENCE DELUXE (1+1)', '2026-12-26', '2026-12-29', 'UHD']);
  assert.deepEqual(d.rooms[0].guests.ADT, ['AKGUEN BESIM', 'AKGUEN SILVE']);
});

const compText = (name, room, pax, org, d2 = '27.12.2026') => ['[[OCR]]', 'COMPLIMENTARY / HOUSE USE FORM', 'RESERVATION DETAILS', `Name & Surname      ${name}`, 'Arrival Date             26.12.2026', `Departure Date          ${d2}`,
  `Room Type               ${room}`, `Pax                          ${pax}`, 'Comp / House Use Type     COMP', 'Company        COMPLIMENTARY', `Organization         ${org}`, 'Purpose of Stay', 'VIP'].join('\n');
const P = (room_no, guests, voucher, room_type = 'JUNIOR SUITE', dep = '2026-12-27', ad = 2) => ({ room_no, guests, voucher, room_type, agency: 'COMPLIMENTARY', board: 'UHD', arrival: '2026-12-26', departure: dep, nights: 1, adults: ad, chd1: 0, chd2: 0, infants: 0, total: 0, currency: 'EUR' });

test('comp formu: OCR metni okunur (oda sayısı toplanır, Pax Z -> 2)', async () => {
  const { parseVoucher } = await import('../lib/checkin/vouchers.js');
  const g = parseVoucher(compText('SELIM KARA VE EKiBI', '1 ODA JSUITE - 2 ODA RS 1+1 - 6 ODA RS 2+1', '15', 'FOGOLIVE'), []);
  assert.equal(g.template, 'Comp Formu'); assert.deepEqual(g.keys, ['FOGOLIVE']); assert.equal(g.comp.rooms, 9); assert.equal(g.comp.pax, 15);
  const i = parseVoucher(compText('JONAS PETRAITIS', 'RS1+1', 'Z', 'E1-0-3KIRA GARANTILI'), []).rooms[0];
  assert.deepEqual([i.oda, i.pax, i.giris, i.cikis, i.gece], ['RS1+1', 2, '2026-12-26', '2026-12-27', 1]);
  assert.equal(parseVoucher(compText('X Y', 'RESIDENCE FAMILY 2+1', '5', 'ABC', '10.1.2027'), []).rooms[0].cikis, '2027-01-10');
});

test('comp formu: Organization = PMS voucher; oda sayısı ve tarih kontrol edilir, bireysel form ad + tarihle bulunur', async () => {
  const { parseVoucher } = await import('../lib/checkin/vouchers.js');
  const pms = [P('1', 'A B', 'FOGOLIVE'), P('2', 'C D', 'FOGOLIVE', 'RESIDENCE DELUXE (1+1)'), P('3', 'E F', 'SKYLINE'), P('4', 'G H', 'SKYLINE'), P('5', 'I J', 'SKYLINE'),
    P('6', 'JONAS PETRAITIS', '', 'RESIDENCE DELUXE (1+1)', '2026-12-27')];
  const run = vouchers => runCheck({ pms, vouchers: vouchers.map((text, n) => ({ name: `f${n}`, text })), parse: t => parseVoucher(t, []), settings: { excludedAgencies: [] } }).rows.filter(r => r.template === 'Comp Formu');
  const ok = run([compText('X', '1 ODA JSUITE - 1 ODA RS 1+1', '4', 'FOGOLIVE')]);
  assert.deepEqual(ok.map(r => r.status), ['ok', 'ok']);
  const sky = run([compText('X', '2 ODA JSUITE', '2', 'SKYLINE')]);
  assert.ok(sky.some(r => r.diffs.some(d => d.field === 'Oda sayısı' && /form 2 \/ PMS 3/.test(d.text))));
  assert.equal(run([compText('X', '3 ODA JSUITE', '6', 'SKYLINE')]).filter(r => r.status !== 'ok').length, 0);
  assert.equal(run([compText('X', '1 ODA JSUITE', '2', 'FOGOLIVE', '28.12.2026')]).filter(r => r.status === 'err').length, 3); // 2 oda tarihi + oda sayısı
  const one = run([compText('JONAS PETRAITIS', 'RS1+1', '2', 'E1-0-3KIRA')]);
  assert.equal(one.length, 1); assert.equal(one[0].room_no, '6'); assert.equal(one[0].status, 'ok'); // tarih, oda tipi (RS1+1) ve kişi sayısı uyumlu
});

test('PDF: takip durumu seçilmemiş satırın sebebi de yazılır; "Sorun yok" ekrandaki adıyla', () => {
  const rows = [
    { kind: 'match', status: 'err', room_no: '1', note: 'ACENTA ARANDI', diffs: [{ text: 'Giriş farklı' }] },
    { kind: 'match', status: 'err', room_no: '2', track: 'onaylandi', diffs: [] }
  ];
  const s = voucherReport({ date: '2026-12-05', now: '', summary: { total: 2, ok: 0, warn: 0, err: 2 }, rows }).sections[0];
  assert.equal(s.rows[0][5], 'Giriş farklı\nACENTA ARANDI');
  assert.equal(s.rows[1][5], 'Sorun yok');
});
