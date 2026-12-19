/* Sıkıştırmasız (STORE) ZIP yazıcı; bağımlılık yok. Bilgi Merkezi yedeği için. ZIP64 yoktur: dosya sayısı en çok 65535, toplam boyut 4 GB altı. */

let TABLO = null;
function crcTablosu() {
  if (TABLO) return TABLO;
  TABLO = new Uint32Array(256);
  for (let n = 0; n < 256; n++) {
    let c = n;
    for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
    TABLO[n] = c >>> 0;
  }
  return TABLO;
}

// Uint8Array → işaretsiz 32 bit CRC-32 (IEEE)
export function crc32(bytes) {
  const t = crcTablosu();
  let c = 0xFFFFFFFF;
  for (let i = 0; i < bytes.length; i++) c = t[(c ^ bytes[i]) & 0xFF] ^ (c >>> 8);
  return (c ^ 0xFFFFFFFF) >>> 0;
}

function dosZaman(d) {
  const yil = Math.max(1980, d.getUTCFullYear());
  return {
    tarih: ((yil - 1980) << 9) | ((d.getUTCMonth() + 1) << 5) | d.getUTCDate(),
    saat: (d.getUTCHours() << 11) | (d.getUTCMinutes() << 5) | (d.getUTCSeconds() >> 1),
  };
}

// ZIP içinde dışarı yazdıracak adlar (.. parçası, baştaki /, ters bölü, boş ad) kabul edilmez (zip-slip)
function adGecerli(ad) {
  return typeof ad === 'string' && ad !== '' && !ad.startsWith('/') && !ad.includes('\\') && !ad.split('/').some((p) => p === '..' || p === '');
}

// [{ name, data: Uint8Array }] → Uint8Array. Dosya adları UTF-8 (genel amaçlı bayrak bit 11).
export function zipStore(files, now = new Date()) {
  if (files.length > 0xFFFF) throw new Error('ZIP en çok 65535 dosya içerebilir.');
  const enc = new TextEncoder();
  const { tarih, saat } = dosZaman(now);
  const kayit = files.map((f) => {
    if (!adGecerli(f.name)) throw new Error(`Geçersiz dosya adı: ${f.name}`);
    return { ad: enc.encode(f.name), data: f.data, crc: crc32(f.data) };
  });
  let toplam = 22;
  for (const k of kayit) toplam += 30 + k.ad.length + k.data.length + 46 + k.ad.length;
  if (toplam >= 0xFFFFFFFF) throw new Error('ZIP 4 GB\'tan küçük olmalı.');
  const out = new Uint8Array(toplam);
  const v = new DataView(out.buffer);
  let p = 0;
  const ofsetler = [];
  for (const k of kayit) {
    ofsetler.push(p);
    v.setUint32(p, 0x04034b50, true);
    v.setUint16(p + 4, 20, true);
    v.setUint16(p + 6, 0x0800, true);
    v.setUint16(p + 8, 0, true);
    v.setUint16(p + 10, saat, true);
    v.setUint16(p + 12, tarih, true);
    v.setUint32(p + 14, k.crc, true);
    v.setUint32(p + 18, k.data.length, true);
    v.setUint32(p + 22, k.data.length, true);
    v.setUint16(p + 26, k.ad.length, true);
    v.setUint16(p + 28, 0, true);
    out.set(k.ad, p + 30);
    out.set(k.data, p + 30 + k.ad.length);
    p += 30 + k.ad.length + k.data.length;
  }
  const dizin = p;
  kayit.forEach((k, i) => {
    v.setUint32(p, 0x02014b50, true);
    v.setUint16(p + 4, 20, true);
    v.setUint16(p + 6, 20, true);
    v.setUint16(p + 8, 0x0800, true);
    v.setUint16(p + 10, 0, true);
    v.setUint16(p + 12, saat, true);
    v.setUint16(p + 14, tarih, true);
    v.setUint32(p + 16, k.crc, true);
    v.setUint32(p + 20, k.data.length, true);
    v.setUint32(p + 24, k.data.length, true);
    v.setUint16(p + 28, k.ad.length, true);
    v.setUint32(p + 42, ofsetler[i], true);
    out.set(k.ad, p + 46);
    p += 46 + k.ad.length;
  });
  v.setUint32(p, 0x06054b50, true);
  v.setUint16(p + 8, kayit.length, true);
  v.setUint16(p + 10, kayit.length, true);
  v.setUint32(p + 12, p - dizin, true);
  v.setUint32(p + 16, dizin, true);
  return out;
}
