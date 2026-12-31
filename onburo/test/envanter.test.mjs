// Envanter hesabı ve görev bağlantıları testleri: node --test test/*.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { envHafta, beklenenGiris, paketeYuvarla, paketKati, toplamEldeki, oneri, tuketim, tamToplam, gelenToplam, urunSatirlari, haftaTuketimi, sayimdaEksik, sayanEldeki } from '../lib/envanter/hesap.js';
import { LINKLER } from '../lib/envanter/link.js';

const bileklik = { tur: 'yogunluk', paket: 50, minimum: 500, kisi_basi: 1 };
const cakmak = { tur: 'sabit', paket: 50, minimum: 50, talep_miktari: 200 };

test('envHafta: pazar gelecek haftaya, pazartesi ve sonrası aynı haftaya', () => {
  assert.equal(envHafta('2027-01-03'), '2027-01-04');
  assert.equal(envHafta('2027-01-04'), '2027-01-04');
  assert.equal(envHafta('2027-01-09'), '2027-01-04');
});

test('beklenenGiris: liste yoksa null, yalnız haftanın girişleri (yetişkin + çocuk)', () => {
  assert.equal(beklenenGiris([], '2027-01-04'), null);
  assert.equal(beklenenGiris([
    { arrival: '2027-01-03', adults: 5, children: 0 },
    { arrival: '2027-01-04', adults: 2, children: 1 },
    { arrival: '2027-01-10', adults: 1, children: null },
    { arrival: '2027-01-11', adults: 7, children: 0 }
  ], '2027-01-04'), 4);
});

test('paketeYuvarla ve paketKati', () => {
  assert.equal(paketeYuvarla(75, 50), 100);
  assert.equal(paketeYuvarla(100, 50), 100);
  assert.equal(paketeYuvarla(0, 50), 0);
  assert.equal(paketeYuvarla(-20, 50), 0);
  assert.equal(paketKati(75, 50), false);
  assert.equal(paketKati(100, 50), true);
});

test('toplamEldeki: departman sayımları ürün başına toplanır', () => {
  assert.deepEqual([...toplamEldeki([{ urun_id: 1, adet: 30 }, { urun_id: 2, adet: 0 }, { urun_id: 1, adet: 20 }])], [[1, 50], [2, 0]]);
});

test('oneri: yoğunluk', () => {
  assert.equal(oneri(bileklik, { eldeki: 500, giris: 1200, pay: 300 }), 1500);
  assert.equal(oneri(bileklik, { eldeki: 500, giris: null, pay: 300 }), null);
  assert.equal(oneri(bileklik, { eldeki: 5000, giris: 1200, pay: 300 }), 0);
  assert.equal(oneri({ ...bileklik, kisi_basi: 2 }, { eldeki: 500, giris: 100, pay: 0 }), 200);
  assert.equal(oneri({ ...bileklik, minimum: 0, kisi_basi: 1.1 }, { eldeki: 0, giris: 3000, pay: 0 }), 3300); // kayan nokta fazlası paket eklemez
});

test('oneri: sabit (giriş listesi gerekmez)', () => {
  assert.equal(oneri(cakmak, { eldeki: 50, giris: null, pay: 0 }), 200);
  assert.equal(oneri(cakmak, { eldeki: 51, giris: null, pay: 0 }), 0);
  assert.equal(oneri({ ...cakmak, talep_miktari: 75 }, { eldeki: 0, giris: null, pay: 0 }), 100);
});

test('tuketim: önceki + gelen - şimdiki; sayım eksikse null', () => {
  assert.equal(tuketim(500, 1500, 700), 1300);
  assert.equal(tuketim(null, 1500, 700), null);
  assert.equal(tuketim(500, 1500, null), null);
});

test('LINKLER: görev bağlantıları', () => {
  assert.deepEqual(Object.fromEntries(Object.entries(LINKLER).map(([k, v]) => [k, v.hash])), {
    'sayim:resepsiyon': 'envanter/sayim/resepsiyon',
    'sayim:bellboy_buggy': 'envanter/sayim/bellboy_buggy',
    'sayim:rezidans': 'envanter/sayim/rezidans',
    talep: 'envanter/talep',
    teslim: 'envanter/teslim'
  });
  assert.ok(Object.values(LINKLER).every(v => v.label));
});

test('tamToplam: sayan departmanlardan biri eksikse null', () => {
  const urun = { id: 'u', ekipler: ['resepsiyon', 'rezidans'] };
  const r = { urun_id: 'u', ekip: 'resepsiyon', adet: 5 };
  assert.equal(tamToplam([r], urun), null);
  assert.equal(tamToplam([r, { urun_id: 'u', ekip: 'rezidans', adet: 0 }], urun), 5);
  assert.equal(tamToplam([], urun), null);
});

test('gelenToplam: o haftanın teslim alınmış tüm talepleri', () => {
  const t = (hafta, teslim_at, gelen) => ({ hafta, teslim_at, env_talep_satir: [{ urun_id: 'u', gelen }] });
  const m = gelenToplam([t('2026-12-28', 'x', 10), t('2026-12-28', 'x', 5), t('2026-12-28', null, null), t('2026-12-21', 'x', 99)], '2026-12-28');
  assert.deepEqual([...m], [['u', 15]]);
});

const iki = { id: 'u', ekipler: ['resepsiyon', 'rezidans'] };
const sat = (ekip, adet) => ({ urun_id: 'u', ekip, adet });

test('urunSatirlari: ürünü artık saymayan departmanın satırı sayılmaz', () => {
  const rows = [sat('resepsiyon', 5), sat('rezidans', 1), sat('bellboy_buggy', 100), { urun_id: 'x', ekip: 'resepsiyon', adet: 9 }];
  assert.deepEqual(urunSatirlari(rows, iki), rows.slice(0, 2));
  assert.equal(tamToplam(rows, iki), 6);
});

test('haftaTuketimi: önceki haftanın ürünü içeren talebi teslim alınmadıysa null', () => {
  const t = (hafta, teslim_at, urun_id = 'u') => ({ hafta, teslim_at, env_talep_satir: [{ urun_id, gelen: teslim_at ? 10 : null }] });
  const d = talepler => ({ hafta: '2026-12-28', onceki: [sat('resepsiyon', 20), sat('rezidans', 0)], simdi: [sat('resepsiyon', 5), sat('rezidans', 0)], talepler });
  assert.equal(haftaTuketimi(iki, d([t('2026-12-21', 'x')])), 25);
  assert.equal(haftaTuketimi(iki, d([t('2026-12-21', 'x'), t('2026-12-21', null)])), null);
  assert.equal(haftaTuketimi(iki, d([t('2026-12-21', null, 'baska'), t('2026-12-28', null)])), 15); // başka ürün / bu haftanın talebi engellemez
  assert.equal(haftaTuketimi(iki, { ...d([]), simdi: [sat('resepsiyon', 5)] }), null);
});

test('sayimdaEksik: sayımını kaydetmiş departmanın saymadığı ürün', () => {
  const urunler = [iki];
  assert.deepEqual(sayimdaEksik(urunler, [{ ekip: 'resepsiyon' }, { ekip: 'rezidans' }], [sat('resepsiyon', 1)]), [{ urun: iki, ekipler: ['rezidans'] }]);
  assert.deepEqual(sayimdaEksik(urunler, [{ ekip: 'resepsiyon' }], [sat('resepsiyon', 1)]), []); // hiç saymayan departman ayrı uyarıda
});

test('sayanEldeki: yalnız ürünü sayan departmanların satırları toplanır', () => {
  const urunler = [{ id: 1, ekipler: ['resepsiyon'] }, { id: 2, ekipler: ['resepsiyon', 'rezidans'] }];
  const satirlar = [
    { urun_id: 1, ekip: 'resepsiyon', adet: 30 }, { urun_id: 1, ekip: 'rezidans', adet: 500 }, // rezidans artık saymıyor
    { urun_id: 2, ekip: 'resepsiyon', adet: 5 }, { urun_id: 2, ekip: 'rezidans', adet: 7 },
    { urun_id: 3, ekip: 'resepsiyon', adet: 9 }
  ];
  assert.deepEqual([...sayanEldeki(urunler, satirlar)], [[1, 30], [2, 12]]);
});
