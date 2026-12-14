/* Kayıt belgesi kontrolü: belgedeki oda no + isim, PMS giriş listesiyle doğrulanır. Saf fonksiyonlar (React/Supabase yok), Node'da test edilir.
   Sonuçlar: 'uyumlu' (yeşil, onaylanabilir) | 'benzer' (sarı, bilinçli onay gerekir) | 'farkli' (kırmızı, onaylanamaz) | 'listede_yok' (istisna kaydı). */
import { key, norm, nameKey, ratio, TITLES } from '../checkin/text.js';

const guestList = r => String(r.guests || '').split('/').map(x => x.trim()).filter(Boolean);
const roomKey = s => key(s);

const ordered = n => norm(n).replace(/-/g, ' ').split(/\s+/).filter(t => t && !TITLES.has(t));
const subset = (x, y) => x.every(t => y.includes(t));

/* seviye 3: birebir (unvan / sıra / Türkçe karakter farkı yok sayılır).
   seviye 2: ad(lar) birebir aynı VE soyad aynı/çok benzer (yazım hatası) ya da yalnızca ek ad farkı (ikinci ad eksik/fazla).
   Yalnızca soyadı uyuşan kayıt (aynı soyadlı aile bireyi) seviye 1'dir, yani onaylanamaz. */
function score(input, guest) {
  const ik = nameKey(input), gk = nameKey(guest);
  if (!ik || !gk) return { level: 1, ratio: 0 };
  if (ik === gk) return { level: 3, ratio: 1 };
  const r = ratio(ik, gk), ti = ordered(input), tg = ordered(guest);
  if (ti.length < 2 || tg.length < 2) return { level: 1, ratio: r };
  const gi = ti.slice(0, -1), gg = tg.slice(0, -1);
  const givenOk = subset(gi, gg) || subset(gg, gi);
  return { level: givenOk && ratio(ti[ti.length - 1], tg[tg.length - 1]) >= 0.8 ? 2 : 1, ratio: r };
}

const everyGuest = (pms, skipRoom) => pms.filter(r => roomKey(r.room_no) !== skipRoom).flatMap(r => guestList(r).map(g => ({ room_no: r.room_no, name: g })));

export function verifyEntry({ room, name }, pms) {
  const rk = roomKey(room), nk = nameKey(name);
  if (!rk) return { sonuc: 'hata', message: 'Oda numarasını girin.' };
  if (!nk) return { sonuc: 'hata', message: 'Belgedeki ismi girin.' };
  const others = everyGuest(pms, rk).map(g => ({ ...g, ...score(name, g.name) }));
  const exactElsewhere = others.filter(g => g.level === 3).map(({ room_no, name: n }) => ({ room_no, name: n }));
  const similarElsewhere = others.filter(g => g.level === 2).sort((a, b) => b.ratio - a.ratio).slice(0, 3).map(({ room_no, name: n }) => ({ room_no, name: n }));
  const rows = pms.filter(r => roomKey(r.room_no) === rk);
  const near = [...exactElsewhere, ...similarElsewhere].slice(0, 4);
  if (!rows.length) {
    // "Check-in alındı mı?" uyarısı yalnızca oda numarası VE isim PMS listesinde hiç geçmiyorsa verilir.
    if (near.length) return { sonuc: 'farkli', pmsRow: null, pmsNames: [], matched: null, ratio: 0, suggestions: near, message: `Bu oda PMS listesinde yok ama isim ${near.map(x => x.room_no).join(', ')} odasında görünüyor. Oda numarasını belgeyle karşılaştırın.` };
    return { sonuc: 'listede_yok', pmsRow: null, pmsNames: [], matched: null, ratio: 0, suggestions: [], message: 'Oda numarası ve isim PMS giriş listesinde yok. Check-in yapıldı mı? Anahtar verilmişse PMS\'te check-in yapılmalıdır.' };
  }

  let best = { level: 0, ratio: -1, name: null, row: rows[0] };
  for (const r of rows) for (const g of guestList(r)) {
    const s = score(name, g);
    if (s.level > best.level || (s.level === best.level && s.ratio > best.ratio)) best = { ...s, name: g, row: r };
  }
  const base = { pmsRow: best.row, pmsNames: rows.flatMap(guestList), matched: best.name, ratio: best.ratio };
  if (best.level === 3) return { ...base, sonuc: 'uyumlu', suggestions: [], message: 'Oda ve isim PMS ile birebir uyuyor.' };
  if (exactElsewhere.length) return { ...base, sonuc: 'farkli', suggestions: exactElsewhere, message: `Bu isim PMS'te ${exactElsewhere.map(x => x.room_no).join(', ')} odasında birebir eşleşiyor, girilen odada değil. Oda numarasını kontrol edin.` };
  if (best.level === 2) return { ...base, sonuc: 'benzer', suggestions: [], message: 'Ad eşleşiyor ancak soyad yazımı veya ek ad farklı. İki ismi harf harf karşılaştırıp aynı kişi olduğundan emin olun.' };
  const single = ordered(name).length < 2;
  return { ...base, sonuc: 'farkli', suggestions: similarElsewhere, message: single ? 'Tek kelime girildi. Ad ve soyadı belgede yazdığı gibi tam girin; yalnızca soyadı uyuşması yeterli değildir.' : 'Bu odadaki misafir belgedeki isimle uyuşmuyor (yalnızca soyadı aynı olması yeterli değildir). Onaylanamaz.' };
}

/* Vardiya mutabakatı: pms giriş satırları + kayıt girdileri (kb_entries) */
export function reconcile(pms, entries) {
  const rooms = new Map(); // oda anahtarı -> ilk satır
  for (const r of pms) if (!rooms.has(roomKey(r.room_no))) rooms.set(roomKey(r.room_no), r);
  const confirmed = new Set(entries.filter(e => e.tur === 'onay').map(e => roomKey(e.oda_no)));
  const missing = [...rooms].filter(([k]) => !confirmed.has(k)).map(([, r]) => r);
  const exceptions = entries.filter(e => e.tur === 'istisna');
  return {
    total: rooms.size,
    confirmed: [...rooms.keys()].filter(k => confirmed.has(k)).length,
    missing,
    openExceptions: exceptions.filter(e => e.durum === 'acik'),
    closedExceptions: exceptions.filter(e => e.durum === 'kapandi')
  };
}
