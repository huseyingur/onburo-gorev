// Kural tabanlı haftalık vardiya üretici (saf fonksiyonlar)
import { addDays } from './util.js';

export const TEAMS = ['Resepsiyon', 'Santral', 'Bell', 'Buggy', 'Rezidans'];
export const DEFAULTS = {
  restRule: true, maxDays: 6, busyAt: 150, busyExtra: 1, nightCAt: 300, people: {},
  min: { 'Resepsiyon||A': 2, 'Resepsiyon||B': 2, 'Resepsiyon||C': 1, 'Santral||A': 1, 'Santral||B': 1,
    'Bell||A': 2, 'Bell||B': 2, 'Bell||C': 1, 'Buggy||A': 1, 'Buggy||B': 1,
    'Rezidans|A|A': 1, 'Rezidans|A|B': 1, 'Rezidans|A|C': 1, 'Rezidans|B|A': 1, 'Rezidans|B|B': 1,
    'Rezidans|B|C': 1, 'Rezidans|C|A': 1, 'Rezidans|C|B': 1, 'Rezidans|C|C': 0 }
};

const T = s => (s.title || '').toLocaleUpperCase('tr');
export const teamOf = (s, cfg) => cfg.people[s.id]?.team ||
  (T(s).includes('BUGGY') ? 'Buggy' : T(s).includes('SANTRAL') ? 'Santral' :
    s.department === 'Rezidans' ? 'Rezidans' : /BELL|INCHARGE/.test(T(s)) ? 'Bell' : 'Resepsiyon');
const isFom = s => T(s) === 'FOM';
const isSup = s => T(s).includes('SUPERVISOR');
const isLead = s => T(s).includes('SHIFT LEADER');

const first = v => v?.split('-')[0];
const last = v => v?.split('-').pop();
/* Elle yazılan vardiya kodunu çözer: "a+d" → "A-D" (A'da başla, D'de bitir). Geçersizse null, boşsa '' döner. */
const KNOWN = ['OFF', 'Y.I', 'A.I', 'U.I', 'R.I', 'CITY'];
export function parseCode(raw) {
  const t = (raw || '').toUpperCase().replace(/\s+/g, '').replace('İ', 'I');
  if (!t) return '';
  if (KNOWN.includes(t) || /^[A-FM]$/.test(t)) return t;
  const m = t.match(/^([A-FM])[+\-/]([A-FM])$/);
  return m ? (m[1] === m[2] ? m[1] : `${m[1]}-${m[2]}`) : null;
}

/* Yayınlanmış plan satırlarından (staff_plan) düzenlenebilir ızgara üretir; publish_shift_draft'ın kodlamasının tersidir. */
export function gridFromPlan(rows) {
  const grid = {};
  for (const r of rows) {
    const v = r.absence_code || (r.end_code && r.end_code !== r.start_code ? `${r.start_code}-${r.end_code}` : r.start_code);
    if (v) (grid[r.staff_id] ||= {})[r.plan_date] = { v, block: r.block || '' };
  }
  return grid;
}

const works = v => v && /^[A-FM](-[A-FM])?$/.test(v);
export const badRest = (prev, next) =>
  (last(prev) === 'B' && first(next) === 'A') || (last(prev) === 'C' && first(next) === 'B');
// C vardiyası ertesi günün 00:00-08:00 saatleridir: ardından yalnızca C, OFF ya da (en kötü ihtimalle) B gelebilir
export const hardRest = (prev, next) => last(prev) === 'C' && works(next) && !['B', 'C'].includes(first(next));

export function needs(cfg, stat) {
  const need = { ...cfg.min };
  if (!stat) return need;
  if (stat.moves >= cfg.busyAt) for (const k of ['Resepsiyon||D', 'Bell||D']) need[k] = cfg.busyExtra;
  if (stat.occupied >= cfg.nightCAt) need['Rezidans|C|C'] = Math.max(1, need['Rezidans|C|C'] || 0);
  return need;
}

/* history: { staffId: { tarih: kod } }, leave: { staffId: { tarih: izinKodu } } */
export function generate({ ws, staff, cfg, history, leave, stats }) {
  const days = [...Array(7)].map((_, i) => addDays(ws, i));
  const grid = {}, offCount = {};
  const list = staff.filter(s => s.active);
  const past = (id, code) => Object.values(history[id] || {}).filter(v => first(v) === code).length;

  // Bell gece değişimi: geçen haftanın gececisi Pzt C çalışıp Sal OFF kullanır; yeni gececi Pzt OFF kullanıp Sal-Paz C çalışır
  // Sabit C'si olan Bell personeli o haftanın gececisidir; yoksa sabit olmayanlar arasında sırayla belirlenir
  const bellAll = list.filter(s => teamOf(s, cfg) === 'Bell');
  const pool = bellAll.filter(s => !cfg.people[s.id]?.fixed);
  const prevNight = bellAll.find(s => last(history[s.id]?.[addDays(ws, -1)]) === 'C' && (!cfg.people[s.id]?.fixed || cfg.people[s.id].fixed === 'C'));
  const night = bellAll.find(s => cfg.people[s.id]?.fixed === 'C') ||
    (pool.some(s => s !== prevNight) ? pool.filter(s => s !== prevNight) : pool).sort((a, b) => past(a.id, 'C') - past(b.id, 'C'))[0];
  const handover = !!(prevNight && night && prevNight !== night);

  // 1) İzinler, gece (C) kapsama ve haftalık OFF
  const nightOff = {};
  const isNightPerson = s => cfg.people[s.id]?.fixed === 'C' || s === night;
  const isNight = s => isNightPerson(s) || last(history[s.id]?.[addDays(ws, -1)]) === 'C';
  const addOff = (s, d) => {
    grid[s.id][d] = { v: 'OFF' };
    const t = teamOf(s, cfg);
    offCount[t + d] = (offCount[t + d] || 0) + 1;
    if (isNightPerson(s)) nightOff[t + d] = (nightOff[t + d] || 0) + 1;
  };
  for (const s of list) {
    grid[s.id] = {};
    days.forEach(d => {
      if (!leave[s.id]?.[d]) return;
      grid[s.id][d] = { v: leave[s.id][d] };
      if (isNightPerson(s)) nightOff[teamOf(s, cfg) + d] = (nightOff[teamOf(s, cfg) + d] || 0) + 1;
    });
  }
  const planOff = s => {
    const g = grid[s.id], p = cfg.people[s.id] || {}, team = teamOf(s, cfg);
    const forced = !handover ? null : s === night ? days[0] : s === prevNight ? days[1] : null;
    if (forced && !g[forced]) addOff(s, forced);
    if (days.some(d => g[d]?.v === 'OFF')) return;
    let run = 0;
    for (let i = 1; i <= 7 && works(history[s.id]?.[addDays(ws, -i)]); i++) run++;
    const limit = Math.max(0, cfg.maxDays - run);
    const free = days.filter(d => !g[d]);
    if (!free.length) return;
    // Gece çalışanlar aynı gün izin kullanmasın: diğer gececiler o gün izindeyse maliyet artar
    const cost = d => (offCount[team + d] || 0) * 10 + (isNightPerson(s) ? (nightOff[team + d] || 0) * 60 : 0) + (stats[d]?.moves || 0) / 100 +
      (days.indexOf(d) > limit ? 100 : 0) - (last(history[s.id]?.[addDays(ws, -1)]) === 'C' && d === days[0] ? 50 : 0);
    const pref = p.off !== undefined && p.off !== '' ? days[+p.off] : null;
    addOff(s, free.includes(pref) ? pref : [...free].sort((a, b) => cost(a) - cost(b))[0]);
  };
  list.filter(isNight).forEach(planOff);

  // Bir (ekip, blok) için gececilerin hepsi yoksa o geceleri tek kişi art arda kapatır, ardından OFF kullanır
  const groups = {};
  for (const n of list.filter(isNightPerson)) {
    const t = teamOf(n, cfg), b = t === 'Rezidans' ? cfg.people[n.id]?.block || 'A' : '';
    (groups[t + '|' + b] ||= { t, b, members: [] }).members.push(n);
  }
  for (const { t, b, members } of Object.values(groups)) {
    const gap = days.filter(d => members.every(n => grid[n.id][d]) && !(handover && d === days[0] && members.includes(night)));
    let runs = [];
    gap.forEach(d => { const r = runs[runs.length - 1]; if (r && r[r.length - 1] === addDays(d, -1)) r.push(d); else runs.push([d]); });
    for (const run of runs) {
      const cover = list.filter(c => teamOf(c, cfg) === t && !isNightPerson(c) && !cfg.people[c.id]?.fixed && !isSup(c) && !isFom(c) &&
        run.every(d => !grid[c.id][d]) && !hardRest(history[c.id]?.[addDays(run[0], -1)], 'C'))
        .sort((x, y) => past(x.id, 'C') - past(y.id, 'C'))[0];
      if (!cover) continue;
      run.forEach(d => { grid[cover.id][d] = b ? { v: 'C', block: b } : { v: 'C' }; });
      const after = addDays(run[run.length - 1], 1);
      if (days.includes(after) && !grid[cover.id][after] && !days.some(d => grid[cover.id][d]?.v === 'OFF')) addOff(cover, after);
    }
  }
  list.filter(s => !isNight(s)).forEach(planOff);

  // 3) Gün gün vardiya dağıtımı
  days.forEach(d => {
    const need = needs(cfg, stats[d]);
    const prev = s => grid[s.id][addDays(d, -1)]?.v ?? history[s.id]?.[addDays(d, -1)];
    const fom = list.find(isFom), sup = list.find(isSup);
    const set = (s, v, block) => { grid[s.id][d] = block ? { v, block } : { v }; };
    if (fom && !grid[fom.id][d]) set(fom, 'E');
    else if (fom && sup && !grid[sup.id][d]) set(sup, 'E');
    const shortRest = (s, c) => cfg.restRule && badRest(prev(s), c) && cfg.people[s.id]?.fixed !== c;
    const clash = (s, code) => (isSup(s) && code === 'C') || ((isSup(s) || isLead(s)) &&
      list.some(o => o !== s && (isSup(o) || isLead(o)) && grid[o.id][d]?.v === code));
    const fixedOf = s => cfg.people[s.id]?.fixed || (s === night ? 'C' : '');
    const usual = s => ['A', 'B', 'C'].sort((a, b) => past(s.id, b) - past(s.id, a))[0];

    // Haftanın ilk gecesini geçen haftanın gececisi tamamlar
    if (d === days[0] && handover && !grid[prevNight.id][d]) set(prevNight, 'C');

    // Santralist izinli/OFF ise çalışan tek kişi D vardiyasında
    const santral = list.filter(s => teamOf(s, cfg) === 'Santral');
    const here = santral.filter(s => !grid[s.id][d]);
    if (santral.length > 1 && here.length === 1) set(here[0], 'D');

    // Sabit E olanlar doğrudan E vardiyasına
    for (const s of list) if (cfg.people[s.id]?.fixed === 'E' && !grid[s.id][d])
      set(s, 'E', teamOf(s, cfg) === 'Rezidans' ? cfg.people[s.id]?.block || 'A' : undefined);

    const elig = (team, code) => list.filter(s => !grid[s.id][d] && teamOf(s, cfg) === team && !hardRest(prev(s), code) && !shortRest(s, code) &&
      (!cfg.people[s.id]?.fixed || cfg.people[s.id].fixed === code)).length;
    const rank = ([k]) => { const [team, , code] = k.split('|'); return code === 'C' ? 0 : (elig(team, 'A') <= elig(team, 'B') ? code === 'A' : code === 'B') ? 1 : 2; };
    const slots = Object.entries(need).filter(([k]) => !k.endsWith('|D')).sort((a, b) => rank(a) - rank(b));
    for (const [key, n] of slots) {
      const [team, block, code] = key.split('|');
      if (team === 'Santral' && santral.some(s => grid[s.id][d]?.v === 'D')) continue;
      const have = list.filter(s => teamOf(s, cfg) === team && (!block || grid[s.id][d]?.block === block) && grid[s.id][d]?.v === code).length;
      for (let i = have; i < n; i++) {
        const score = s => (cfg.people[s.id]?.fixed === code ? 100 : 0) + (s === night && code === 'C' ? 80 : 0) +
          (first(prev(s)) === code ? 20 : 0) + (usual(s) === code ? 10 : 0) +
          (block && cfg.people[s.id]?.block === block ? 15 : 0) - past(s.id, code) * (code === 'C' && team === 'Bell' ? 2 : 0);
        const find = relax => list.filter(s => !grid[s.id][d] && teamOf(s, cfg) === team && !clash(s, code) &&
          (!cfg.people[s.id]?.fixed || cfg.people[s.id].fixed === code) && !hardRest(prev(s), code) &&
          (!shortRest(s, code) || (relax && last(prev(s)) === 'C' && code === 'B')))
          .sort((a, b) => score(b) - score(a))[0];
        const pick = find(false) || find(true);
        if (pick) set(pick, code, block);
      }
    }
    // Minimumdan artan personel
    const cnt = (team, code) => list.filter(s => teamOf(s, cfg) === team && grid[s.id][d]?.v === code).length;
    const free = team => list.filter(s => !grid[s.id][d] && teamOf(s, cfg) === team && fixedOf(s) !== 'C');
    // Yoğun günlerde ek D vardiyası (öğlen desteği)
    for (const team of ['Resepsiyon', 'Bell']) for (let i = 0; i < (need[team + '||D'] || 0); i++) {
      const pick = free(team).find(s => !cfg.people[s.id]?.fixed && !clash(s, 'D') && !hardRest(prev(s), 'D'));
      if (pick) set(pick, 'D');
    }
    // Artan personel: sabah (A) hiçbir zaman akşamdan (B) az olmasın, fark en çok 1 olsun
    const dOk = s => !cfg.people[s.id]?.fixed && !clash(s, 'D') && !hardRest(prev(s), 'D');
    for (const team of ['Resepsiyon', 'Bell', 'Buggy']) for (;;) {
      const ok = (s, c) => !clash(s, c) && !hardRest(prev(s), c) && (!cfg.people[s.id]?.fixed || cfg.people[s.id].fixed === c) && !shortRest(s, c);
      const best = c => free(team).filter(s => ok(s, c))
        .sort((a, b) => ((first(prev(b)) === c) * 20 + (usual(b) === c) * 10) - ((first(prev(a)) === c) * 20 + (usual(a) === c) * 10))[0];
      const want = cnt(team, 'A') <= cnt(team, 'B') ? 'A' : 'B';
      const other = want === 'A' ? 'B' : 'A';
      let code = want, pick = best(want);
      // Kısa dinlenme yerine D: bir gün önce çalışan kişi öğlen (D) vardiyasına alınır
      if (!pick) { const dp = free(team).find(dOk); if (want === 'A' && dp) { set(dp, 'D'); continue; } code = other; pick = best(other); if (!pick && dp) { set(dp, 'D'); continue; } }
      if (!pick) break;
      set(pick, code);
    }
    // Rezidans'ta fazla personel her zaman D vardiyasında (C'den sonra D olamaz, o zaman B)
    for (const s of list.filter(x => !grid[x.id][d] && teamOf(x, cfg) === 'Rezidans')) {
      const bad = hardRest(prev(s), 'D');
      set(s, bad ? 'B' : 'D', bad && teamOf(s, cfg) === 'Rezidans' ? cfg.people[s.id]?.block || 'A' : undefined);
    }
    for (const s of list.filter(x => !grid[x.id][d])) {
      const order = [fixedOf(s), first(prev(s)), usual(s), 'A', 'B'].filter(c => ['A', 'B', 'C'].includes(c));
      const nightOk = cfg.people[s.id]?.fixed === 'C' || cnt(teamOf(s, cfg), 'C') < (need[teamOf(s, cfg) + '||C'] || 0);
      const okC = c => !clash(s, c) && !hardRest(prev(s), c) && (c !== 'C' || (fixedOf(s) === 'C' && nightOk));
      const code = order.find(c => okC(c) && !shortRest(s, c)) || (!cfg.people[s.id]?.fixed && okC('D') ? 'D' : order.find(okC)) || 'B';
      set(s, code, teamOf(s, cfg) === 'Rezidans' ? cfg.people[s.id]?.block || 'A' : undefined);
    }
    // Gün sonu: akşam sabahtan fazlaysa fazla kişiyi sabaha (fark 2+ ve dinlenmesi uygunsa), olmazsa D'ye kaydır
    for (const team of ['Resepsiyon', 'Bell', 'Buggy']) for (let g = 0; g < 5 && cnt(team, 'A') < cnt(team, 'B'); g++) {
      const movers = list.filter(s => teamOf(s, cfg) === team && grid[s.id][d]?.v === 'B' && !cfg.people[s.id]?.fixed)
        .sort((a, b) => (first(prev(b)) === 'A') - (first(prev(a)) === 'A'));
      const canA = s => !clash(s, 'A') && !hardRest(prev(s), 'A') && !shortRest(s, 'A');
      const diff = cnt(team, 'B') - cnt(team, 'A');
      const toA = diff >= 2 && movers.find(canA);
      if (toA) { set(toA, 'A'); continue; }
      const toD = movers.filter(dOk).sort((a, b) => canA(a) - canA(b))[0];
      if (!toD) break;
      set(toD, 'D');
    }
    // Akşam tek kişi kalıyorsa ve sabah fazlaysa, sabahtan bir kişi öğlen (D) vardiyasına alınır
    for (const team of ['Resepsiyon', 'Bell']) {
      if (cnt(team, 'B') !== 1 || cnt(team, 'A') <= 1 || list.some(s => teamOf(s, cfg) === team && grid[s.id][d]?.v === 'D')) continue;
      const toD = list.filter(s => teamOf(s, cfg) === team && grid[s.id][d]?.v === 'A' && dOk(s))[0];
      if (toD) set(toD, 'D');
    }
  });
  return grid;
}

export function check({ ws, staff, cfg, grid, history, pending, stats }) {
  const out = [];
  const list = staff.filter(s => grid[s.id]);
  [...Array(7)].forEach((_, i) => {
    const d = addDays(ws, i), day = d.slice(8) + '.' + d.slice(5, 7);
    const miss = {};
    for (const [key, n] of Object.entries(needs(cfg, stats[d]))) {
      const [team, block, code] = key.split('|');
      if (code === 'D') continue;
      const have = list.filter(s => { const c = grid[s.id][d]; return teamOf(s, cfg) === team && (!block || c?.block === block) && c?.v.split('-').includes(code); }).length;
      if (have >= n) continue;
      if (['Resepsiyon', 'Bell', 'Buggy', 'Santral'].includes(team)) miss[team] = (miss[team] || 0) + (n - have);
      else out.push(`${day}: ${team}${block ? ' ' + block + ' blok' : ''} ${code} vardiyasında ${n - have} kişi eksik`);
    }
    // Öğlen (D) vardiyasındakiler sabah/akşam açığını karşılar; geriye kalan eksik tek uyarıda
    for (const [team, m] of Object.entries(miss)) {
      const dn = list.filter(s => teamOf(s, cfg) === team && grid[s.id][d]?.v === 'D').length;
      if (team === 'Santral' && dn > 0) continue;
      if (m - dn > 0) out.push(`${day}: ${team} vardiyasında ${m - dn} kişi eksik`);
    }
    for (const team of ['Resepsiyon', 'Bell']) {
      const n = c => list.filter(s => teamOf(s, cfg) === team && grid[s.id][d]?.v === c).length;
      if (n('A') < n('B')) out.push(`${day}: ${team} sabah (${n('A')}) akşamdan (${n('B')}) az`);
      if (n('B') === 1 && !list.some(s => teamOf(s, cfg) === team && grid[s.id][d]?.v === 'D')) out.push(`${day}: ${team} akşam vardiyasında tek kişi var`);
    }
    const heads = list.filter(s => isSup(s) || isLead(s)).map(s => grid[s.id][d]?.v).filter(works);
    if (new Set(heads).size < heads.length) out.push(`${day}: Supervisor ve Shift Leader aynı vardiyada`);
    for (const s of list) {
      const v = grid[s.id][d]?.v;
      if (isSup(s) && v?.split('-').includes('C')) out.push(`${day}: ${s.full_name} supervisor gece vardiyasında olamaz`);
      const pv = grid[s.id][addDays(d, -1)]?.v ?? history[s.id]?.[addDays(d, -1)];
      if (hardRest(pv, v)) out.push(`${day}: ${s.full_name} C vardiyasından sonra ${v} olamaz (00-08 çalıştı)`);
      else if (badRest(pv, v) && cfg.people[s.id]?.fixed !== v) out.push(`${day}: ${s.full_name} kısa dinlenme`);
      if (pending[s.id]?.[d]) out.push(`${day}: ${s.full_name} için bekleyen izin talebi (${pending[s.id][d]})`);
    }
  });
  for (const s of list) {
    let run = 0;
    for (let i = -7; i < 7; i++) {
      const d = addDays(ws, i);
      run = works(i < 0 ? history[s.id]?.[d] : grid[s.id][d]?.v) ? run + 1 : 0;
      if (i >= 0 && run === cfg.maxDays + 1) out.push(`${s.full_name}: ${cfg.maxDays} günden fazla kesintisiz çalışma`);
    }
  }
  return out;
}
