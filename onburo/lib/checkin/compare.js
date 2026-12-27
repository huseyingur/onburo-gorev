/* Voucher odası ile PMS satırını karşılaştırır ve tüm voucher setini PMS ile eşler. Python referansıyla aynı kurallar.
   Durumlar: 'err' (❌ hata), 'warn' (⚠️ kontrol et), 'ok' (✅). Son karar insandadır. */
import { key, nameKey, nameTokens, ratio } from './text.js';
import { codeKey, roomCode, boardKey, findRoomMap } from './rooms.js';

const PLACEHOLDER = new Set(['NONAME', 'NN', 'TBA', 'TBC', 'UNKNOWN', 'NAMELIST', 'GUEST', 'ISIMYOK']);
const isPlaceholder = n => PLACEHOLDER.has(key(n));
const guestsOf = rm => [...rm.guests.ADT, ...rm.guests.CHD, ...rm.guests.INF];
// Kısa isim, uzun ismin tam kelimelerinin alt kümesi mi? (yalnız eksik orta ad: "GULEL"~"GULELEL" gibi
// gerçek yazım farklarını "benzer" uyarısından kaçırmamak için önek/kısmi eşleşme KABUL EDİLMEZ, kelime tam aynı olmalı)
const isSubset = (small, big) => small.length > 0 && small.every(t => big.includes(t));

/* Dönen: { errs: [{field, voucher, pms, text}], warns: [...], fields: [{label, voucher, pms, level}] }
   fields, ayrıntı panelinde Voucher | PMS yan yana gösterilir. */
export function compare(v, r, maps = [], agency = '') {
  const errs = [], warns = [], fields = [];
  const missing = [['oda', 'oda tipi'], ['konsept', 'konsept'], ['giris', 'giriş'], ['cikis', 'çıkış']].filter(([k]) => v[k] === null && !(v.pax != null && k === 'konsept')).map(x => x[1]);
  if (missing.length) warns.push({ field: 'Okunamadı', text: `Voucher'dan okunamadı: ${missing.join(', ')}` });

  const add = (label, vv, pv, bad) => {
    fields.push({ label, voucher: vv ?? '—', pms: pv ?? '—', level: bad ? 'err' : null });
    if (bad) errs.push({ field: label, voucher: vv, pms: pv, text: `${label}: voucher ${vv} / PMS ${pv}` });
  };
  const chk = (label, a, b) => { if (a === null || a === undefined) fields.push({ label, voucher: '—', pms: b ?? '—', level: null }); else add(label, a, b, a !== b); };

  chk('Giriş', v.giris, r.arrival);
  chk('Çıkış', v.cikis, r.departure);
  chk('Gece', v.gece, r.nights);
  let unknownRoom = null;
  const pmsRoom = codeKey(r.room_type), pmsKeys = [pmsRoom, roomCode(r.room_type)]; // ad veya kod
  const m = v.oda ? findRoomMap(maps, agency, v.oda) : null;
  if (m && pmsRoom) add('Oda tipi', v.oda, r.room_type, !m.pms_codes.some(x => pmsKeys.includes(codeKey(x))));
  else if (v.oda && pmsRoom && (pmsKeys.includes(codeKey(v.oda)) || key(v.oda) === key(r.room_type))) add('Oda tipi', v.oda, r.room_type, false);
  else if (v.pax != null && v.oda && pmsRoom) add('Oda tipi', v.oda, r.room_type, true); // comp formunda yazılan oda tipi PMS'ten farklı
  else {
    if (v.oda && !m) unknownRoom = v.oda;
    fields.push({ label: 'Oda tipi', voucher: v.oda ?? '—', pms: r.room_type || '—', level: 'warn' });
    if (v.oda) warns.push({ field: 'Oda tipi', text: !pmsRoom ? 'PMS\'te oda tipi boş' : `Oda tipi eşleştirmesi tanımlı değil: ${v.oda} / PMS ${r.room_type}` });
  }
  if (v.pax != null) { /* comp formunda pansiyon yok */ }
  else if (v.konsept) add('Konsept', v.konsept, r.board, boardKey(v.konsept) !== boardKey(r.board));
  else fields.push({ label: 'Konsept', voucher: '—', pms: r.board, level: 'warn' });
  if (v.pax != null) { // comp formu: toplam kişi (OCR hatasına karşı yalnız uyarı)
    const tot = r.adults + r.chd1 + r.chd2 + r.infants, bad = v.pax !== tot;
    fields.push({ label: 'Kişi sayısı', voucher: v.pax, pms: tot, level: bad ? 'warn' : null });
    if (bad) warns.push({ field: 'Kişi sayısı', text: `Kişi sayısı: form ${v.pax} / PMS ${tot}` });
  } else {
    chk('Yetişkin', v.guests.ADT.length, r.adults);
    chk('Çocuk+Bebek', v.guests.CHD.length + v.guests.INF.length, r.chd1 + r.chd2 + r.infants);
  }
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

    // Eksik orta ad / kesik soyad: bir taraf diğerinin alt kümesiyse tam eşleşme say (uyarı üretme)
    const vt = nameTokens(n);
    let subset = null;
    for (const [pk, pn] of pmsNames) {
      const pt = pk.split(' ');
      if (isSubset(vt, pt) || isSubset(pt, vt)) { subset = [pk, pn]; break; }
    }
    if (subset) { pmsNames.delete(subset[0]); nameRows.push({ voucher: n, pms: subset[1], level: null }); continue; }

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
  for (const left of v.pax != null ? [] : pmsNames.values()) {
    errs.push({ field: 'İsim', voucher: null, pms: left, text: `İsim voucher'da yok: ${left}` });
    nameRows.push({ voucher: '—', pms: left, level: 'err' });
  }
  return { errs, warns, fields, nameRows, unknownRoom };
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
  const maps = settings.roomMap || [], skip = settings.excludedAgencies || [];
  const byNo = new Map();
  for (const r of pms) if (r.voucher) byNo.set(r.voucher, [...(byNo.get(r.voucher) || []), r]);
  const rows = [], seen = new Set(), comps = [];
  const push = row => rows.push({ id: rows.length, fields: [], nameRows: [], diffs: [], ...row });
  // kind: match (voucher ile eşleşen oda) | unmatched (eşleşmeyenler bölümü)
  for (const f of vouchers) {
    if (f.error) { push({ kind: 'unmatched', status: 'err', voucher_no: f.name, room_no: '', agency: '', guests: '', diffs: [{ field: 'Dosya', text: `PDF okunamadı (${f.error})`, level: 'err' }] }); continue; }
    let v;
    try { v = parse(f.text); } catch (e) { push({ kind: 'unmatched', status: 'err', voucher_no: f.name, room_no: '', agency: '', guests: '', diffs: [{ field: 'Dosya', text: `PDF okunamadı (${e.message})`, level: 'err' }] }); continue; }
    if (!v) { push({ kind: 'unmatched', status: 'err', voucher_no: f.name, room_no: '', agency: '', guests: '', text: f.text, diffs: [{ field: 'Dosya', text: 'Voucher formatı tanınmadı', level: 'err' }] }); continue; }
    if (v.comp) { comps.push({ f, v }); continue; }
    const vid = v.keys.find(Boolean) || f.name;
    const cand = v.keys.map(k => (k ? byNo.get(k) : null)).find(Boolean) || null;
    const allGuests = rm => [...rm.guests.ADT, ...rm.guests.CHD, ...rm.guests.INF].join(', ');
    if (!cand) { push({ kind: 'unmatched', status: 'err', voucher_no: vid, room_no: '', agency: '', guests: v.rooms.map(allGuests).join(' | '), template: v.template, notInPms: true, giris: v.rooms[0]?.giris, cikis: v.rooms[0]?.cikis, oda: [...new Set(v.rooms.map(rm => rm.oda).filter(Boolean))].join(', '),
      diffs: [{ field: 'Voucher no', text: 'PMS raporunda bu voucher no yok', level: 'err' }] }); continue; }
    let free = [...cand];
    for (const rm of v.rooms) {
      if (!free.length) { push({ kind: 'match', status: 'err', voucher_no: vid, room_no: '', agency: cand[0].agency, guests: allGuests(rm), template: v.template, diffs: [{ field: 'Oda', text: `PMS'te karşılığı yok: ${allGuests(rm)}`, level: 'err' }] }); continue; }
      let r = free[0], best = -1;
      for (const x of free) { const s = similarity(rm, x); if (s > best) { r = x; best = s; } }
      free = free.filter(x => x !== r); seen.add(r);
      const c = compare(rm, r, maps, v.template);
      push({ kind: 'match', status: status(c.errs, c.warns), voucher_no: vid, room_no: r.room_no, agency: r.agency, guests: r.guests, template: v.template, text: f.text, unknownRoom: c.unknownRoom,
        diffs: [...c.errs.map(d => ({ ...d, level: 'err' })), ...c.warns.map(d => ({ ...d, level: 'warn' }))], fields: c.fields, nameRows: c.nameRows });
    }
    for (const r of free) {
      seen.add(r);
      push({ kind: 'match', status: 'err', voucher_no: vid, room_no: r.room_no, agency: r.agency, guests: r.guests, template: v.template, diffs: [{ field: 'Oda', text: `PMS'te var, voucher'da yok (${r.guests})`, level: 'err' }] });
    }
  }
  compForms(comps);
  for (const r of pms) {
    if (seen.has(r) || excluded(r.agency, skip)) continue;
    push({ kind: 'unmatched', status: 'warn', voucher_no: r.voucher || '(yok)', room_no: r.room_no, agency: r.agency, guests: r.guests, diffs: [{ field: 'Voucher', text: `Voucher yüklenmedi (${r.guests})`, level: 'warn' }] });
  }
  /* Comp / House Use formları: Organization = PMS'teki voucher no.
     Grup (PMS'te o voucherlı odalar varsa): oda tipi önemsiz, form oda sayısı = PMS oda sayısı ve tarihler.
     Bireysel (PMS'te voucher yok): ad + geliş tarihiyle PMS satırı bulunur, normal karşılaştırma yapılır. */
  function compForms(list) {
    const groups = new Map(), single = [];
    for (const x of list) {
      const k = key(x.v.comp.org), has = k && pms.some(r => r.voucher && key(r.voucher) === k);
      if (has) groups.set(k, [...(groups.get(k) || []), x]); else single.push(x);
    }
    for (const [k, forms] of groups) {
      const cand = pms.filter(r => r.voucher && key(r.voucher) === k), org = forms[0].v.comp.org;
      const want = forms.reduce((s, x) => s + x.v.comp.rooms, 0);
      for (const r of cand) {
        seen.add(r);
        const ref = (forms.find(x => x.v.rooms[0].giris === r.arrival && x.v.rooms[0].cikis === r.departure) || forms[0]).v.rooms[0];
        const d = [['Giriş', ref.giris, r.arrival], ['Çıkış', ref.cikis, r.departure]];
        const bad = d.filter(([, a, b]) => a !== b);
        push({ kind: 'match', status: bad.length ? 'err' : 'ok', voucher_no: org, room_no: r.room_no, agency: r.agency, guests: r.guests, template: 'Comp Formu',
          diffs: bad.map(([l, a, b]) => ({ field: l, text: `${l}: form ${a ?? '—'} / PMS ${b}`, level: 'err' })), fields: d.map(([l, a, b]) => ({ label: l, voucher: a ?? '—', pms: b, level: a !== b ? 'err' : null })) });
      }
      if (want !== cand.length) push({ kind: 'match', status: 'err', voucher_no: org, room_no: '', agency: cand[0].agency, guests: `Form: ${want} oda · PMS: ${cand.length} oda`, template: 'Comp Formu',
        diffs: [{ field: 'Oda sayısı', text: `Oda sayısı: form ${want} / PMS ${cand.length}`, level: 'err' }] });
    }
    for (const { f, v } of single) {
      const rm = v.rooms[0];
      const nameHit = r => { const pk = r.guests.split('/').map(nameKey); return rm.guests.ADT.some(g => pk.some(p => ratio(nameKey(g), p) >= 0.8)); };
      const r = pms.find(x => !seen.has(x) && x.arrival === rm.giris && nameHit(x));
      const no = (v.comp.org || f.name).slice(0, 32);
      if (!r) { push({ kind: 'unmatched', status: 'err', voucher_no: no, room_no: '', agency: '', guests: rm.guests.ADT.join(' / '), template: 'Comp Formu', notInPms: true, giris: rm.giris, cikis: rm.cikis, oda: rm.oda || '',
        diffs: [{ field: 'Comp formu', text: 'PMS giriş listesinde bu form için kayıt bulunamadı (ad + geliş tarihi)', level: 'err' }] }); continue; }
      seen.add(r);
      const c = compare(rm, r, maps, 'Comp Formu');
      push({ kind: 'match', status: status(c.errs, c.warns), voucher_no: no, room_no: r.room_no, agency: r.agency, guests: r.guests, template: 'Comp Formu', text: f.text, unknownRoom: c.unknownRoom,
        diffs: [...c.errs.map(d => ({ ...d, level: 'err' })), ...c.warns.map(d => ({ ...d, level: 'warn' }))], fields: c.fields, nameRows: c.nameRows });
    }
  }
  return { rows, summary: summarize(rows) };
}

export const summarize = rows => ({
  total: rows.length, ok: rows.filter(x => x.status === 'ok').length,
  warn: rows.filter(x => x.status === 'warn').length, err: rows.filter(x => x.status === 'err').length
});
