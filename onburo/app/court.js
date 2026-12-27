"use client";
// Kort Rezervasyon (Padel & Tenis) — onburo/app/court.js
// Erişim: rezidans, santralist, supervisor, manager, admin. Kurallar veritabanında (migration_v41_court.sql); burası yalnızca arayüz.
import { Fragment, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState } from "react";
import { supabase } from "../lib/supabase"; // ← export adı farklıysa düzeltin

const TZ = "Europe/Nicosia";
const ALLOWED = ["rezidans", "santralist", "supervisor", "shift_leader", "manager", "admin", "kort"];
const SL = ["08:00-09:30", "09:30-11:00", "11:00-12:30", "12:30-14:00", "14:00-15:30", "15:30-17:00", "17:00-18:30", "18:30-20:00", "20:00-21:30"];
const DN = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"];
const COURTS = { padel: "Padel", tenis: "Tenis" };

/* ---------- Tarih yardımcıları (KKTC saati, yaz/kış saatine duyarlı) ---------- */
function nowNic() {
  const p = new Intl.DateTimeFormat("en-CA", { timeZone: TZ, year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).formatToParts(new Date());
  const g = (t) => p.find((x) => x.type === t).value;
  return `${g("year")}-${g("month")}-${g("day")} ${g("hour")}:${g("minute")}`;
}
const addDays = (s, n) => { const d = new Date(s + "T00:00:00Z"); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
const mondayOf = (s) => addDays(s, -((new Date(s + "T00:00:00Z").getUTCDay() + 6) % 7));
const trDate = (s) => `${s.slice(8, 10)}.${s.slice(5, 7)}.${s.slice(0, 4)}`;
const monthEnd = (s) => new Date(Date.UTC(+s.slice(0, 4), +s.slice(5, 7), 0)).toISOString().slice(0, 10);
const started = (d, s) => nowNic() >= `${d} ${SL[s].slice(0, 5)}`;
const norm = (s) => String(s || "").trim().toUpperCase().replace(/\s+/g, "");
const errText = (e) => String((e && e.message) || e).replace(/^Exception: /, "");

/* Uygulamanın gerçek arka planına bakıp açık/koyu paleti seçer (ana uygulamanın değişken adlarına bağımlı değildir) */
function useTheme(ref) {
  const [t, setT] = useState("light");
  useEffect(() => {
    const calc = () => {
      let el = ref.current && ref.current.parentElement, bg = null;
      while (el) {
        const m = (getComputedStyle(el).backgroundColor || "").match(/[\d.]+/g);
        if (m && (m.length < 4 || +m[3] > 0.5)) { bg = m.map(Number); break; }
        el = el.parentElement;
      }
      if (!bg) bg = window.matchMedia("(prefers-color-scheme: dark)").matches ? [16, 21, 28] : [255, 255, 255];
      setT((0.2126 * bg[0] + 0.7152 * bg[1] + 0.0722 * bg[2]) / 255 < 0.5 ? "dark" : "light");
    };
    calc();
    const mo = new MutationObserver(calc);
    mo.observe(document.documentElement, { attributes: true });
    mo.observe(document.body, { attributes: true });
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    mq.addEventListener && mq.addEventListener("change", calc);
    return () => { mo.disconnect(); mq.removeEventListener && mq.removeEventListener("change", calc); };
  }, [ref]);
  return t;
}

async function fetchPages(build) {
  let out = [], i = 0;
  for (;;) {
    const { data, error } = await build().range(i, i + 999);
    if (error) throw error;
    out = out.concat(data);
    if (data.length < 1000) return out;
    i += 1000;
  }
}

export default function Court({ readOnly = false }) {
  const [me, setMe] = useState(null); // {group, username, admin}
  const [court, setCourt] = useState("padel");
  const [mon, setMon] = useState(() => mondayOf(nowNic().slice(0, 10)));
  const [rows, setRows] = useState([]);
  const [apts, setApts] = useState([]);
  const [q, setQ] = useState("");
  const [status, setStatus] = useState("Yükleniyor…");
  const [dlg, setDlg] = useState(null); // {date, slot}
  const [showReport, setShowReport] = useState(false);
  const [showLog, setShowLog] = useState(false);
  const root = useRef(null);
  const theme = useTheme(root);
  const monRef = useRef(mon);
  useLayoutEffect(() => { monRef.current = mon; });

  /* Kullanıcı ve yetki */
  useEffect(() => {
    (async () => {
      const { data: u } = await supabase.auth.getUser();
      const { data: p } = await supabase.from("profiles").select("user_group, username").eq("id", u?.user?.id).maybeSingle();
      const g = p?.user_group || "";
      setMe({ group: g, username: p?.username || "", ok: ALLOWED.includes(g), admin: g === "admin" || g === "manager" });
    })();
  }, []);

  /* Daire listesi (bir kez) */
  useEffect(() => {
    if (!me?.ok) return;
    fetchPages(() => supabase.from("court_apartments").select("block, floor, apt_no, note").order("id"))
      .then(setApts).catch((e) => setStatus("Daire listesi alınamadı: " + errText(e)));
  }, [me]);

  /* Rezervasyonlar: görünen hafta + o haftanın ayı (rapor için) */
  const load = useCallback(async () => {
    const m = monRef.current, thu = addDays(m, 3);
    const from = [m, thu.slice(0, 8) + "01"].sort()[0], to = [addDays(m, 6), monthEnd(thu)].sort().reverse()[0];
    try {
      const r = await fetchPages(() => supabase.from("court_reservations").select("*").gte("date", from).lte("date", to).order("date").order("slot"));
      setRows(r); setStatus("");
    } catch (e) { setStatus("Yükleme hatası: " + errText(e)); }
  }, []);

  useEffect(() => { if (me?.ok) load(); }, [me, mon, load]);

  /* Canlı güncelleme (+ yedek olarak 30 sn’de bir) */
  useEffect(() => {
    if (!me?.ok) return;
    let t;
    const bump = () => { clearTimeout(t); t = setTimeout(load, 600); };
    const ch = supabase.channel("court-res").on("postgres_changes", { event: "*", schema: "public", table: "court_reservations" }, bump).subscribe();
    const iv = setInterval(load, 30000);
    return () => { clearTimeout(t); clearInterval(iv); supabase.removeChannel(ch); };
  }, [me, load]);

  const live = useMemo(() => {
    const m = {};
    rows.forEach((r) => { if (r.status !== "iptal") m[`${r.court}|${r.date}|${r.slot}`] = r; });
    return m;
  }, [rows]);

  const days = useMemo(() => [...Array(7)].map((_, i) => addDays(mon, i)), [mon]);
  const nq = norm(q);
  const today = nowNic().slice(0, 10);
  const nowStr = nowNic();
  let filled = 0, blocks = 0;
  days.forEach((d) => SL.forEach((_, si) => { const r = live[`${court}|${d}|${si}`]; if (r) { r.kind === "b" ? blocks++ : filled++; } }));
  const free = 63 - filled - blocks;
  const pct = Math.round((filled / Math.max(1, 63 - blocks)) * 100);
  const hits = nq ? days.reduce((n, d) => n + SL.filter((_, si) => { const r = live[`${court}|${d}|${si}`]; return r && r.kind !== "b" && norm(r.apt) === nq; }).length, 0) : 0;

  return (
    <div className="ct" data-theme={theme} ref={root}>
      <Css />
      {!me ? <p className="mu">Yükleniyor…</p> : !me.ok ? <p className="mu">Bu modülü kullanma yetkiniz yok.</p> : (
        <>
          {readOnly && <div className="note">Önizleme modu: kayıt eklenemez veya değiştirilemez.</div>}
          <div className="hd">
            <div>
              <h2>Kort Rezervasyon</h2>
              <p className="sub">Padel ve tenis kortları · haftalık takvim</p>
            </div>
            <div className="acts">
              <button className="btn" onClick={() => setShowReport(true)}>Rapor</button>
              {me.admin && <button className="btn" onClick={() => setShowLog(true)}>İşlem kayıtları</button>}
            </div>
          </div>

          <div className="tb">
            <div className="seg">
              {Object.entries(COURTS).map(([k, v]) => <button key={k} className={court === k ? "on" : ""} onClick={() => setCourt(k)}>{v}</button>)}
            </div>
            <div className="srch">
              <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Daire ara (ör. A-171)" />
              {nq && <span className="mu">{hits} kayıt</span>}
            </div>
            <span className="sp" />
            <div className="nav">
              <button className="btn ic" onClick={() => setMon(addDays(mon, -7))} aria-label="Önceki hafta">‹</button>
              <b className="rng">{trDate(days[0]).slice(0, 5)} – {trDate(days[6])}</b>
              <button className="btn ic" onClick={() => setMon(addDays(mon, 7))} aria-label="Sonraki hafta">›</button>
              <button className="btn" onClick={() => setMon(mondayOf(today))}>Bugün</button>
            </div>
          </div>

          <div className="wrap">
            <div className="gd" role="grid">
              <div className="gh t" role="columnheader">Saat</div>
              {days.map((d, i) => (
                <div key={d} className={"gh" + (d === today ? " today" : "")} role="columnheader">
                  <span>{DN[i]}</span>
                  <small>{trDate(d).slice(0, 5)}</small>
                  {d === today && <em>Bugün</em>}
                </div>
              ))}
              {SL.map((s, si) => (
                <Fragment key={s}>
                  <div className="gt" role="rowheader">{s.replace("-", "–")}</div>
                  {days.map((d, di) => {
                    const r = live[`${court}|${d}|${si}`];
                    const past = nowStr >= `${d} ${s.slice(0, 5)}`;
                    let c = "c";
                    if (d === today) c += " tdy";
                    if (di > 4) c += " we";
                    if (past) c += " past";
                    if (r) c += r.kind === "b" ? " b" : r.status === "katilmadi" ? " n" : " r";
                    if (r && nq && r.kind !== "b" && norm(r.apt) === nq) c += " hl";
                    if (nq && r && r.kind !== "b" && norm(r.apt) !== nq) c += " dim";
                    const tip = r ? `${r.by_username || ""} · ${new Date(r.updated_at).toLocaleString("tr-TR", { timeZone: TZ })}${r.note ? " · " + r.note : ""}` : "Rezervasyon ekle";
                    return (
                      <div key={d} role="gridcell" className={c} title={tip} onClick={() => !readOnly && setDlg({ date: d, slot: si })}>
                        {r && <span className="chip">{r.apt}{r.status === "katilmadi" && <small>katılmadı</small>}</span>}
                      </div>
                    );
                  })}
                </Fragment>
              ))}
            </div>
          </div>

          <div className="ft">
            <div className="stat">
              <div className="bar2"><i style={{ width: `${pct}%` }} /></div>
              <span><b>%{pct}</b> dolu · {filled} rezervasyon{blocks ? ` · ${blocks} blok` : ""} · {free} boş {status && <em className="mu"> · {status}</em>}</span>
            </div>
            <div className="lg">
              <span><i className="k r" />Rezervasyon</span>
              <span><i className="k b" />Blok</span>
              <span><i className="k n" />Katılmadı</span>
            </div>
          </div>
          <div className="note">Eşit kullanım hakkı için her daire haftada 1 padel ve 2 tenis kortu rezervasyonu yapabilir. İptal edilmeden katılım sağlanmayan rezervasyonlarda sistem 7 gün boyunca yeniden rezervasyon yapılmasına izin vermez.</div>

          {dlg && <CellDialog key={`${court}${dlg.date}${dlg.slot}`} court={court} cell={dlg} rec={live[`${court}|${dlg.date}|${dlg.slot}`]} apts={apts} me={me} onClose={() => setDlg(null)} onDone={() => { setDlg(null); load(); }} />}
          {showReport && <Report rows={rows} mon={mon} onClose={() => setShowReport(false)} />}
          {showLog && <LogView onClose={() => setShowLog(false)} />}
        </>
      )}
    </div>
  );
}

/* ---------- Hücre penceresi ---------- */
function CellDialog({ court, cell, rec, apts, me, onClose, onDone }) {
  const { date, slot } = cell;
  const [type, setType] = useState(rec ? rec.kind : "r");
  const [sel, setSel] = useState(rec && rec.kind === "r" ? rec.apt : "");
  const [text, setText] = useState(rec && rec.kind === "b" ? rec.apt : "");
  const [note, setNote] = useState(rec?.note || "");
  const [msg, setMsg] = useState("");
  const [force, setForce] = useState(false);
  const [busy, setBusy] = useState(false);

  const byNo = useMemo(() => { const m = {}; apts.forEach((a) => (m[a.apt_no] = m[a.apt_no] || []).push(a)); return m; }, [apts]);
  const found = useMemo(() => {
    if (type !== "r") return [];
    const s = norm(text);
    const m = /^([A-Z]\d?)-(\d+)$/.exec(s) || /^([A-Z])(\d+)$/.exec(s);
    if (m) return apts.filter((a) => a.block === m[1] && a.apt_no === m[2]);
    return /^\d+$/.test(s) ? byNo[s] || [] : [];
  }, [text, type, apts, byNo]);

  const isR = rec && rec.kind === "r", kn = rec?.status === "katilmadi", st = started(date, slot);
  const showSave = !(kn && !me.admin);
  const showCancel = isR && !kn && (!st || me.admin);
  const showNoShow = isR && !kn && st;
  const showUndo = kn && me.admin;
  const showDelete = rec && (me.admin || rec.kind === "b");

  async function run(fn, args) {
    setBusy(true); setMsg("");
    const { error } = await supabase.rpc(fn, args);
    setBusy(false);
    if (!error) return onDone();
    const t = errText(error);
    if (t.startsWith("KOTA|")) { setMsg(t.slice(5)); setForce(true); } else setMsg(t);
  }
  function save() {
    const apt = type === "b" ? text.trim() : sel;
    if (!apt) return setMsg(type === "b" ? "Blok açıklaması yazın." : "Önce daire numarasını yazıp listeden bir daire seçin.");
    run("court_save", { p_court: court, p_date: date, p_slot: slot, p_kind: type, p_apt: apt, p_note: note.trim(), p_force: force });
  }
  const setSt = (s) => run("court_set_status", { p_id: rec.id, p_status: s });

  return (
    <div className="mask show" onClick={(e) => e.target === e.currentTarget && onClose()}>
      <div className="dlg">
        <div className="dh"><b>{COURTS[court]} · {SL[slot].replace("-", "–")}</b><span>{trDate(date)}</span></div>
        <label>Tür</label>
        <select value={type} onChange={(e) => { setType(e.target.value); setText(""); setSel(""); }}>
          <option value="r">Rezervasyon</option><option value="b">Blok (bakım, antrenman vb.)</option>
        </select>
        <label>{type === "b" ? "Blok açıklaması" : "Daire numarası yazın (ör. 25) veya blok ile (ör. B-25)"}</label>
        <input autoFocus autoComplete="off" value={text} onChange={(e) => { setText(e.target.value); if (type === "r") setSel(""); }} />
        {type === "r" && (
          <>
            <div className="ar">
              {text && !found.length && <div className="mu">Eşleşen daire yok.</div>}
              {found.map((a) => (
                <button key={a.block + a.apt_no} onClick={() => { setSel(`${a.block}-${a.apt_no}`); setText(""); }}>
                  Blok {a.block} · Kat {a.floor} · Daire {a.apt_no}{a.note ? ` (${a.note})` : ""}
                </button>
              ))}
            </div>
            {sel && <div className="sel">Seçili: {sel}</div>}
          </>
        )}
        <label>Not (isteğe bağlı)</label>
        <input value={note} maxLength={200} onChange={(e) => setNote(e.target.value)} />
        {msg && <div className="warn">{msg}</div>}
        <div className="row">
          {showSave && <button className="pri" disabled={busy} onClick={save}>Kaydet</button>}
          {showCancel && <button className="dng" disabled={busy} onClick={() => setSt("iptal")}>İptal et</button>}
          {showNoShow && <button disabled={busy} onClick={() => setSt("katilmadi")}>Katılmadı</button>}
          {showUndo && <button disabled={busy} onClick={() => setSt("aktif")}>Katılmadı işaretini geri al</button>}
          {showDelete && <button className="dng" disabled={busy} onClick={() => window.confirm("Kayıt kalıcı olarak silinsin mi?") && run("court_delete", { p_id: rec.id })}>Sil</button>}
          <span className="sp" /><button onClick={onClose}>Kapat</button>
        </div>
      </div>
    </div>
  );
}

/* ---------- Rapor ---------- */
function Report({ rows, mon, onClose }) {
  const [weekly, setWeekly] = useState(true);
  const thu = addDays(mon, 3), ym = thu.slice(0, 7), w0 = mon, w6 = addDays(mon, 6);
  const nDays = weekly ? 7 : +monthEnd(thu).slice(8);
  const R = rows.filter((r) => (weekly ? r.date >= w0 && r.date <= w6 : r.date.slice(0, 7) === ym));
  const per = Object.keys(COURTS).map((c) => {
    const x = R.filter((r) => r.court === c), bl = x.filter((r) => r.kind === "b" && r.status !== "iptal").length;
    const u = x.filter((r) => r.kind === "r" && r.status !== "iptal").length, tot = nDays * 9;
    return { c, u, tot, bl, pct: Math.round((u / Math.max(1, tot - bl)) * 100), ip: x.filter((r) => r.kind === "r" && r.status === "iptal").length, kn: x.filter((r) => r.status === "katilmadi").length };
  });
  const m = {};
  R.filter((r) => r.kind === "r" && r.status !== "iptal").forEach((r) => {
    const o = m[r.apt] || (m[r.apt] = { p: 0, t: 0, k: 0 });
    r.court === "padel" ? o.p++ : o.t++;
    if (r.status === "katilmadi") o.k++;
  });
  const top = Object.entries(m).sort((a, b) => b[1].p + b[1].t - (a[1].p + a[1].t) || a[0].localeCompare(b[0])).slice(0, 10);
  return (
    <div className="mask show" onClick={(e) => e.target === e.currentTarget && onClose()}>
      <div className="dlg big">
        <div className="row" style={{ margin: "0 0 8px" }}>
          <button className={weekly ? "on" : ""} onClick={() => setWeekly(true)}>Haftalık</button>
          <button className={!weekly ? "on" : ""} onClick={() => setWeekly(false)}>Aylık</button>
          <span className="sp" /><button onClick={onClose}>Kapat</button>
        </div>
        <b>{weekly ? `${trDate(w0)} – ${trDate(w6)}` : `${ym.slice(5)}/${ym.slice(0, 4)}`}</b>
        <h3>Doluluk</h3>
        <table><thead><tr><th>Kort</th><th>Dolu</th><th>Toplam</th><th>Blok</th><th>Doluluk</th><th>İptal</th><th>Katılmadı</th></tr></thead>
          <tbody>{per.map((p) => <tr key={p.c}><td>{COURTS[p.c]}</td><td>{p.u}</td><td>{p.tot}</td><td>{p.bl}</td><td>%{p.pct}</td><td>{p.ip}</td><td>{p.kn}</td></tr>)}</tbody></table>
        <h3>En çok kullanan daireler</h3>
        <table><thead><tr><th>#</th><th>Daire</th><th>Toplam</th><th>Padel</th><th>Tenis</th><th>Katılmadı</th></tr></thead>
          <tbody>{top.length ? top.map(([a, o], i) => <tr key={a}><td>{i + 1}</td><td>{a}</td><td>{o.p + o.t}</td><td>{o.p}</td><td>{o.t}</td><td>{o.k}</td></tr>) : <tr><td colSpan={6}>Bu dönemde kayıt yok.</td></tr>}</tbody></table>
      </div>
    </div>
  );
}

/* ---------- İşlem kayıtları (yalnızca admin/manager; RLS de zorunlu kılar) ---------- */
function LogView({ onClose }) {
  const [f, setF] = useState({ user: "", from: "", to: "", action: "" });
  const [rows, setRows] = useState(null);
  const [err, setErr] = useState("");
  const list = useCallback(async () => {
    setRows(null); setErr("");
    let qy = supabase.from("court_log").select("at, username, action, detail").order("id", { ascending: false }).limit(500);
    if (f.user.trim()) qy = qy.ilike("username", `%${f.user.trim()}%`);
    if (f.from) qy = qy.gte("day", f.from);
    if (f.to) qy = qy.lte("day", f.to);
    if (f.action) qy = qy.eq("action", f.action);
    const { data, error } = await qy;
    if (error) { setErr(errText(error)); setRows([]); } else setRows(data);
  }, [f]);
  useEffect(() => { list(); }, []); // eslint-disable-line react-hooks/exhaustive-deps, react-hooks/set-state-in-effect -- yalnızca açılışta; sonrası "Listele" düğmesiyle; veri yükleme; sonuç state’e yazılır
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  return (
    <div className="mask show" onClick={(e) => e.target === e.currentTarget && onClose()}>
      <div className="dlg big">
        <div className="row" style={{ margin: "0 0 8px" }}><b>İşlem kayıtları (en yeni 500)</b><span className="sp" /><button onClick={onClose}>Kapat</button></div>
        <div className="flt">
          <input placeholder="Kullanıcı" value={f.user} onChange={set("user")} />
          <input type="date" value={f.from} onChange={set("from")} title="Başlangıç" />
          <input type="date" value={f.to} onChange={set("to")} title="Bitiş" />
          <select value={f.action} onChange={set("action")}>
            <option value="">Tüm işlemler</option>
            {["EKLE", "DEĞİŞTİR", "İPTAL", "KATILMADI", "KATILMADI GERİ ALINDI", "SİL"].map((a) => <option key={a}>{a}</option>)}
          </select>
          <button className="pri" onClick={list}>Listele</button>
        </div>
        {err && <div className="warn">{err}</div>}
        <div style={{ overflowX: "auto", marginTop: 8 }}>
          <table><thead><tr><th>Zaman</th><th>Kullanıcı</th><th>İşlem</th><th>Detay</th></tr></thead>
            <tbody>
              {rows === null ? <tr><td colSpan={4}>Yükleniyor…</td></tr>
                : rows.length ? rows.map((r, i) => <tr key={i}><td>{new Date(r.at).toLocaleString("tr-TR", { timeZone: TZ })}</td><td>{r.username}</td><td>{r.action}</td><td>{r.detail}</td></tr>)
                : <tr><td colSpan={4}>Kayıt bulunamadı.</td></tr>}
            </tbody></table>
        </div>
      </div>
    </div>
  );
}

/* ---------- Stil: yalnızca .ct altında; açık/koyu palet arka plana göre otomatik seçilir ---------- */
function Css() {
  return <style>{`
.ct{--tx:#1b2430;--mu:#6b7685;--card:#fff;--bd:#e3e7ee;--soft:#f3f5f9;--hd:#223f6b;--hdt:#fff;--ac:#2f6fe4;--act:#fff;
--r:#e6efff;--rt:#1d3f7a;--b:#fdecec;--bt:#b42318;--n:#fff1dc;--nt:#955700;--tdy:rgba(47,111,228,.07);--wk:#fafbfd;
--wr:#fff6dd;--wrt:#7a5b00;--shadow:0 1px 2px rgba(16,24,40,.06);color:var(--tx);font-size:14px;line-height:1.45;font-family:inherit}
.ct[data-theme=dark]{--tx:#e8ecf2;--mu:#98a3b3;--card:#1a212b;--bd:#2d3744;--soft:#222b37;--hd:#24457d;--ac:#5b8fe0;
--r:#1f3552;--rt:#cfe0ff;--b:#4a2326;--bt:#ff9a9a;--n:#5a3b12;--nt:#ffd59a;--tdy:rgba(91,143,224,.10);--wk:#1d2530;
--wr:#3d3414;--wrt:#f0d27a;--shadow:none}
.ct *{box-sizing:border-box}
.ct h2{font-size:20px;margin:0;font-weight:700;letter-spacing:-.01em}.ct h3{margin:18px 0 8px;font-size:14px}
.ct .sub{margin:2px 0 0;color:var(--mu);font-size:13px}.ct .mu{color:var(--mu);font-size:13px}.ct .sp{flex:1}
.ct .hd{display:flex;flex-wrap:wrap;gap:12px;align-items:flex-end;justify-content:space-between;margin-bottom:14px}
.ct .acts,.ct .nav,.ct .row,.ct .flt{display:flex;gap:8px;align-items:center;flex-wrap:wrap}
.ct .tb{display:flex;flex-wrap:wrap;gap:10px;align-items:center;margin-bottom:12px}
.ct button{font:inherit;color:var(--tx);background:var(--card);border:1px solid var(--bd);border-radius:8px;padding:7px 13px;cursor:pointer;box-shadow:var(--shadow)}
.ct button:hover{background:var(--soft)}.ct button:disabled{opacity:.5;cursor:default}
.ct button.pri,.ct .seg button.on,.ct button.on{background:var(--ac);border-color:var(--ac);color:var(--act)}
.ct button.dng{color:var(--bt);border-color:var(--bt)}
.ct .ic{width:34px;padding:7px 0;font-size:18px;line-height:1}
.ct .seg{display:inline-flex;background:var(--soft);border:1px solid var(--bd);border-radius:10px;padding:3px;gap:2px}
.ct .seg button{border:0;background:transparent;box-shadow:none;padding:6px 18px;border-radius:7px;font-weight:600}
.ct .rng{min-width:132px;text-align:center}
.ct input,.ct select{font:inherit;color:var(--tx);background:var(--card);border:1px solid var(--bd);border-radius:8px;padding:8px 11px;width:100%}
.ct input:focus,.ct select:focus{outline:2px solid var(--ac);outline-offset:-1px}
.ct .srch{display:flex;align-items:center;gap:8px}.ct .srch input{width:200px}
.ct .wrap{overflow-x:auto;border:1px solid var(--bd);border-radius:12px;background:var(--card);box-shadow:var(--shadow)}
.ct table{display:table;border-collapse:separate;border-spacing:0;width:100%;table-layout:auto}
.ct thead{display:table-header-group}.ct tbody{display:table-row-group}.ct tr{display:table-row}.ct th,.ct td{display:table-cell}
.ct .gd{display:grid;grid-template-columns:104px repeat(7,minmax(92px,1fr));min-width:780px;margin:0 -1px -1px 0}
.ct .gd>div{border-right:1px solid var(--bd);border-bottom:1px solid var(--bd);min-width:0}
.ct .gh{background:var(--hd);color:var(--hdt);font-weight:600;padding:9px 4px;text-align:center;position:relative;line-height:1.3}
.ct .gh span{display:block}.ct .gh small{display:block;font-weight:400;opacity:.85;font-size:12px}
.ct .gh.today{background:var(--ac);color:var(--act)}
.ct .gh em{position:absolute;top:3px;right:5px;font-style:normal;font-size:10px;opacity:.9}
.ct .gh.t{position:sticky;left:0;z-index:3}
.ct .gt{position:sticky;left:0;z-index:2;background:var(--card);color:var(--mu);font-size:12.5px;font-weight:600;white-space:nowrap;display:flex;align-items:center;justify-content:center;padding:4px 8px;min-height:46px}
.ct .gd .c{display:flex;align-items:center;justify-content:center;min-height:46px;padding:4px;cursor:pointer;transition:background .1s}
.ct .gd .we{background:var(--wk)}.ct .gd .tdy{background:var(--tdy)}
.ct .gd .c:not(.r):not(.b):not(.n):hover{background:var(--soft)}
.ct .gd .c:not(.r):not(.b):not(.n):hover::after{content:"+";color:var(--mu);font-size:18px}
.ct .gd .past:not(.r):not(.b):not(.n){background-image:repeating-linear-gradient(135deg,transparent 0 6px,rgba(128,128,128,.07) 6px 7px)}
.ct .chip{display:inline-flex;flex-direction:column;align-items:center;justify-content:center;min-width:70%;max-width:100%;padding:5px 8px;border-radius:8px;font-weight:700;white-space:nowrap;text-transform:uppercase}
.ct .chip small{font-weight:600;font-size:10px;text-transform:none;opacity:.9}
.ct .r .chip{background:var(--r);color:var(--rt)}.ct .b .chip{background:var(--b);color:var(--bt)}.ct .n .chip{background:var(--n);color:var(--nt)}
.ct .r.past .chip{opacity:.75}.ct .dim .chip{opacity:.3}
.ct .hl .chip{outline:3px solid #f5a623;outline-offset:1px}
.ct .ft{display:flex;flex-wrap:wrap;gap:10px 24px;align-items:center;justify-content:space-between;margin:12px 2px 0}
.ct .stat{display:flex;align-items:center;gap:10px;font-size:13px;color:var(--mu)}.ct .stat b{color:var(--tx)}
.ct .bar2{width:120px;height:8px;border-radius:99px;background:var(--soft);border:1px solid var(--bd);overflow:hidden}
.ct .bar2 i{display:block;height:100%;background:var(--ac);border-radius:99px}
.ct .lg{display:flex;gap:14px;font-size:12.5px;color:var(--mu)}.ct .lg span{display:inline-flex;align-items:center;gap:6px}
.ct .k{width:12px;height:12px;border-radius:4px;display:inline-block}.ct .k.r{background:var(--r);border:1px solid var(--rt)}.ct .k.b{background:var(--b);border:1px solid var(--bt)}.ct .k.n{background:var(--n);border:1px solid var(--nt)}
.ct .note{margin:14px 0 0;padding:10px 13px;background:var(--wr);color:var(--wrt);border-radius:10px;font-size:13px}
.ct .mask{position:fixed;inset:0;background:rgba(10,15,25,.55);display:none;align-items:center;justify-content:center;padding:16px;z-index:100}
.ct .mask.show{display:flex}
.ct .dlg{background:var(--card);border:1px solid var(--bd);border-radius:14px;padding:18px;width:100%;max-width:420px;max-height:92vh;overflow:auto;box-shadow:0 20px 50px rgba(0,0,0,.3)}
.ct .dh{display:flex;flex-direction:column;gap:2px;margin-bottom:6px}.ct .dh b{font-size:16px}.ct .dh span{color:var(--mu);font-size:13px}
.ct .dlg label{display:block;margin:12px 0 5px;font-size:12.5px;color:var(--mu);font-weight:600}
.ct .row{margin-top:16px}
.ct .warn{margin-top:12px;padding:9px 11px;background:var(--wr);color:var(--wrt);border-radius:8px;font-size:13px}
.ct .ar{display:flex;flex-direction:column;gap:5px;margin-top:6px}.ct .ar button{text-align:left;width:100%}
.ct .sel{margin-top:8px;padding:8px 11px;background:var(--r);color:var(--rt);border-radius:8px;font-weight:700}
.ct .big{max-width:880px}
.ct .big table{min-width:560px}.ct .big th,.ct .big td{padding:7px 9px;text-align:left;border-bottom:1px solid var(--bd);font-size:13px;vertical-align:top}
.ct .big th{background:var(--soft);font-weight:600;color:var(--mu)}
.ct .flt>*{width:auto;flex:1 1 130px}
@media(max-width:640px){.ct .srch input{width:150px}.ct .lg{display:none}}
`}</style>;
}
