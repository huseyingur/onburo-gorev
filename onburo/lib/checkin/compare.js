/* Voucher odası ile PMS satırını karşılaştırır ve tüm voucher setini PMS ile eşler. Python referansıyla aynı kurallar.
   Durumlar: 'err' (❌ hata), 'warn' (⚠️ kontrol et), 'ok' (✅). Son karar insandadır. */
import { key, norm, nameKey, ratio } from './text.js';

const PLACEHOLDER = new Set(['NONAME', 'NN', 'TBA', 'TBC', 'UNKNOWN', 'NAMELIST', 'GUEST', 'ISIMYOK']);
const isPlaceholder = n => PLACEHOLDER.has(key(n));
const guestsOf = rm => [...rm.guests.ADT, ...rm.guests.CHD, ...rm.guests.INF];
const aliasMap = aliases => new Map(aliases.map(a => [key(a.voucher_key), key(a.pms_key)]));

/* Oda tipi: voucher ile PMS'teki oda tipi karşılaştırılır (PMS'teki "verilen oda tipi" dikkate alınmaz).
   Kelime bazlı içerme yeterlidir: voucher "Superior Oda" ↔ PMS "SUPERIOR FRENCH ROOM" uyumludur.
   Genel kelimeler (ODA, ROOM...) sayılmaz; "1 + 1" ile "(1+1)" aynıdır. */
const GENERIC = new Set(['ODA', 'ODASI', 'ROOM', 'ROOMS', 'TYPE', 'TIPI']);
const roomTokens = s => norm(s).replace(/\s*\+\s*/g, '+').replace(/[^A-Z0-9+]+/g, ' ').split(' ').filter(t => t && !GENERIC.has(t));
const subset = (x, y) => x.length > 0 && x.every(t => y.includes(t));

export function roomMatches(voucherRoom, pmsRoom, aliases = []) {
  let a = key(voucherRoom); const b = key(pmsRoom);
  a = aliasMap(aliases).get(a) ?? a;
  if (a === b || b.startsWith(a) || a.startsWith(b)) return true;
  const ta = roomTokens(voucherRoom), tb = roomTokens(pmsRoom);
  return subset(ta, tb) || subset(tb, ta);
}

/* Dönen: { errs: [{field, voucher, pms, text}], warns: [...], fields: [{label, voucher, pms, level}] }
   fields, ayrıntı panelinde Voucher | PMS yan yana gösterilir. */
export function compare(v, r, aliases = [], text = '') {
  const errs = [], warns = [], fields = [];
  const missing = [['oda', 'oda tipi'], ['konsept', 'konsept'], ['giris', 'giriş'], ['cikis', 'çıkış']].filter(([k]) => v[k] === null).map(x => x[1]);
  if (missing.length) warns.push({ field: 'Okunamadı', text: `Voucher'dan okunamadı: ${missing.join(', ')}` });

  const add = (label, vv, pv, bad) => {
    fields.push({ label, voucher: vv ?? '—', pms: pv ?? '—', level: bad ? 'err' : null });
    if (bad) errs.push({ field: label, voucher: vv, pms: pv, text: `${label}: voucher ${vv} / PMS ${pv}` });
  };
  const chk = (label, a, b) => { if (a === null || a === undefined) fields.push({ label, voucher: '—', pms: b ?? '—', level: null }); else add(label, a, b, a !== b); };

  chk('Giriş', v.giris, r.arrival);
  chk('Çıkış', v.cikis, r.departure);
  chk('Gece', v.gece, r.nights);
  if (v.oda) add('Oda tipi', v.oda, r.room_type, !roomMatches(v.oda, r.room_type, aliases));
  else if (text && subset(roomTokens(r.room_type), roomTokens(text))) { // oda tipi satırı ayıklanamadı ama PMS'teki oda tipi voucher metninde geçiyor
    fields.push({ label: 'Oda tipi', voucher: '(metinde bulundu)', pms: r.room_type, level: null });
    const i = warns.findIndex(w => w.field === 'Okunamadı');
    if (i >= 0) { const left = missing.filter(m => m !== 'oda tipi'); if (left.length) warns[i].text = `Voucher'dan okunamadı: ${left.join(', ')}`; else warns.splice(i, 1); }
  } else fields.push({ label: 'Oda tipi', voucher: '—', pms: r.room_type, level: 'warn' });
  if (v.konsept) add('Konsept', v.konsept, r.board, v.konsept !== key(r.board));
  else fields.push({ label: 'Konsept', voucher: '—', pms: r.board, level: 'warn' });
  chk('Yetişkin', v.guests.ADT.length, r.adults);
  chk('Çocuk+Bebek', v.guests.CHD.length + v.guests.INF.length, r.chd1 + r.chd2 + r.infants);
  if (v.toplam !== null) {
    const bad = v.para !== r.currency || Math.abs(v.toplam - r.total) > 0.5;
    const vt = `${v.toplam.toFixed(2)} ${v.para}`, pt = `${r.total.toFixed(2)} ${r.currency}`;
    fields.push({ label: 'Fiyat', voucher: vt, pms: pt, level: bad ? 'err' : null });
    if (bad) errs.push({ field: 'Fiyat', voucher: vt, pms: pt, text: `Fiyat: voucher ${vt} / PMS ${pt}` });
  }

  // İsimler: tam eşleşme uyumlu, benzerlik >= 0.8 uyarı, aksi hata
  const pmsNames = new Map(r.guests.split('/').map(n => [nameKey(n), n.trim()]));
  const nameRows = [];
  // "NO NAME" gibi yer tutucu isimler gerçek isim sayılmaz: gerçek isimler eşleştikten sonra kalan PMS ismiyle eşlenir, hata üretmez.
  const real = guestsOf(v).filter(n => !isPlaceholder(n)), holders = guestsOf(v).filter(isPlaceholder);
  for (const n of real) {
    const k = nameKey(n);
    if (pmsNames.has(k)) { nameRows.push({ voucher: n, pms: pmsNames.get(k), level: null }); pmsNames.delete(k); continue; }
    let best = null, bestR = -1;
    for (const p of pmsNames.keys()) { const q = ratio(k, p); if (q > bestR) { best = p; bestR = q; } }
    if (best !== null && bestR >= 0.8) {
      const pn = pmsNames.get(best); pmsNames.delete(best);
      warns.push({ field: 'İsim', voucher: n, pms: pn, text: `İsim benzer: voucher ${n} / PMS ${pn}` });
      nameRows.push({ voucher: n, pms: pn, level: 'warn' });
    } else {
      errs.push({ field: 'İsim', voucher: n, pms: null, text: `İsim PMS'te yok: ${n}` });
      nameRows.push({ voucher: n, pms: '—', level: 'err' });
    }
  }
  for (const n of holders) {
    const [pk, pn] = pmsNames.entries().next().value || [];
    if (pk !== undefined) pmsNames.delete(pk);
    nameRows.push({ voucher: n, pms: pn ?? '—', level: null });
  }
  for (const left of pmsNames.values()) {
    errs.push({ field: 'İsim', voucher: null, pms: left, text: `İsim voucher'da yok: ${left}` });
    nameRows.push({ voucher: '—', pms: left, level: 'err' });
  }
  return { errs, warns, fields, nameRows };
}

const similarity = (rm, r) => {
  const pk = r.guests.split('/').map(nameKey);
  return guestsOf(rm).reduce((s, g) => s + Math.max(0, ...pk.map(p => ratio(nameKey(g), p))), 0);
};

const status = (errs, warns) => (errs.length ? 'err' : warns.length ? 'warn' : 'ok');
const excluded = (agency, list) => list.some(x => key(agency).includes(key(x)));

/* pms: parsePms().rows
   vouchers: [{ name, text?, error? }] (text: PDF'ten çıkarılan metin)
   parse: (text) => parseVoucher sonucu (ayarlardaki konsept tablosu ile)
   Dönen satırlar: { id, kind, status, room_no, agency, voucher_no, guests, diffs, fields, nameRows, template } */
export function runCheck({ pms, vouchers, parse, settings }) {
  const aliases = settings.aliases || [], skip = settings.excludedAgencies || [];
  const byNo = new Map();
  for (const r of pms) if (r.voucher) byNo.set(r.voucher, [...(byNo.get(r.voucher) || []), r]);
  const rows = [], seen = new Set();
  const push = row => rows.push({ id: rows.length, fields: [], nameRows: [], diffs: [], ...row });
  // kind: match (voucher ile eşleşen oda) | unmatched (eşleşmeyenler bölümü)
  for (const f of vouchers) {
    if (f.error) { push({ kind: 'unmatched', status: 'err', voucher_no: f.name, room_no: '', agency: '', guests: '', diffs: [{ field: 'Dosya', text: `PDF okunamadı (${f.error})`, level: 'err' }] }); continue; }
    let v;
    try { v = parse(f.text); } catch (e) { push({ kind: 'unmatched', status: 'err', voucher_no: f.name, room_no: '', agency: '', guests: '', diffs: [{ field: 'Dosya', text: `PDF okunamadı (${e.message})`, level: 'err' }] }); continue; }
    if (!v) { push({ kind: 'unmatched', status: 'err', voucher_no: f.name, room_no: '', agency: '', guests: '', text: f.text, diffs: [{ field: 'Dosya', text: 'Voucher formatı tanınmadı', level: 'err' }] }); continue; }
    const vid = v.keys.find(Boolean) || f.name;
    const cand = v.keys.map(k => (k ? byNo.get(k) : null)).find(Boolean) || null;
    const allGuests = rm => [...rm.guests.ADT, ...rm.guests.CHD, ...rm.guests.INF].join(', ');
    if (!cand) { push({ kind: 'unmatched', status: 'err', voucher_no: vid, room_no: '', agency: '', guests: v.rooms.map(allGuests).join(' | '), template: v.template, diffs: [{ field: 'Voucher no', text: 'PMS raporunda bu voucher no yok', level: 'err' }] }); continue; }
    let free = [...cand];
    for (const rm of v.rooms) {
      if (!free.length) { push({ kind: 'match', status: 'err', voucher_no: vid, room_no: '', agency: cand[0].agency, guests: allGuests(rm), template: v.template, diffs: [{ field: 'Oda', text: `PMS'te karşılığı yok: ${allGuests(rm)}`, level: 'err' }] }); continue; }
      let r = free[0], best = -1;
      for (const x of free) { const s = similarity(rm, x); if (s > best) { r = x; best = s; } }
      free = free.filter(x => x !== r); seen.add(r);
      const c = compare(rm, r, aliases, f.text);
      push({ kind: 'match', status: status(c.errs, c.warns), voucher_no: vid, room_no: r.room_no, agency: r.agency, guests: r.guests, template: v.template, text: f.text,
        diffs: [...c.errs.map(d => ({ ...d, level: 'err' })), ...c.warns.map(d => ({ ...d, level: 'warn' }))], fields: c.fields, nameRows: c.nameRows });
    }
    for (const r of free) {
      seen.add(r);
      push({ kind: 'match', status: 'err', voucher_no: vid, room_no: r.room_no, agency: r.agency, guests: r.guests, template: v.template, diffs: [{ field: 'Oda', text: `PMS'te var, voucher'da yok (${r.guests})`, level: 'err' }] });
    }
  }
  for (const r of pms) {
    if (seen.has(r) || excluded(r.agency, skip)) continue;
    push({ kind: 'unmatched', status: 'warn', voucher_no: r.voucher || '(yok)', room_no: r.room_no, agency: r.agency, guests: r.guests, diffs: [{ field: 'Voucher', text: `Voucher yüklenmedi (${r.guests})`, level: 'warn' }] });
  }
  return { rows, summary: summarize(rows) };
}

export const summarize = rows => ({
  total: rows.length, ok: rows.filter(x => x.status === 'ok').length,
  warn: rows.filter(x => x.status === 'warn').length, err: rows.filter(x => x.status === 'err').length
});
