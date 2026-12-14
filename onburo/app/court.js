"use client";
// Kort Rezervasyon (Padel & Tenis) — onburo/app/court.js
// Erişim: rezidans, supervisor, manager, admin. Kurallar veritabanında (migration_v41_court.sql); burası yalnızca arayüz.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { supabase } from "../lib/supabase"; // ← export adı farklıysa düzeltin

const TZ = "Europe/Nicosia";
const ALLOWED = ["rezidans", "supervisor", "manager", "admin"];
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
  const monRef = useRef(mon);
  monRef.current = mon;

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
  let filled = 0;

  if (!me) return <div className="ct"><Css /><p className="mu">Yükleniyor…</p></div>;
  if (!me.ok) return <div className="ct"><Css /><p className="mu">Bu modülü kullanma yetkiniz yok.</p></div>;

  return (
    <div className="ct">
      <Css />
      {readOnly && <div className="note" style={{ marginTop: 0, marginBottom: 10 }}>Önizleme modu: kayıt eklenemez veya değiştirilemez.</div>}
      <div className="bar">
        <h2>Kort Rezervasyon</h2><span className="sp" />
        <button onClick={() => setShowReport(true)}>Rapor</button>
        {me.admin && <button onClick={() => setShowLog(true)}>İşlem kayıtları</button>}
      </div>
      <div className="bar">
        {Object.entries(COURTS).map(([k, v]) => <button key={k} className={court === k ? "on" : ""} onClick={() => setCourt(k)}>{v}</button>)}
        <span className="sp" />
        <button onClick={() => setMon(addDays(mon, -7))}>‹</button>
        <b>{trDate(days[0])} – {trDate(days[6])}</b>
        <button onClick={() => setMon(addDays(mon, 7))}>›</button>
        <button onClick={() => setMon(mondayOf(nowNic().slice(0, 10)))}>Bugün</button>
      </div>
      <div className="bar">
        <input value={q} onChange={(e) => setQ(e.target.value)} placeholder="Daire ara (ör. A-171)" style={{ maxWidth: 220 }} />
        
      </div>

      <div className="wrap">
        <table>
          <thead>
            <tr><th>Saat</th>{days.map((d, i) => <th key={d}>{DN[i]}<small>{trDate(d)}</small></th>)}</tr>
          </thead>
          <tbody>
            {SL.map((s, si) => (
              <tr key={s}>
                <td className="t">{s.replace("-", "–")}</td>
                {days.map((d) => {
                  const r = live[`${court}|${d}|${si}`];
                  if (r) filled++;
                  let c = "c";
                  if (r) c += r.kind === "b" ? " b" : r.status === "katilmadi" ? " n" : " r";
                  if (r && nq && r.kind !== "b" && norm(r.apt) === nq) c += " hl";
                  const tip = r ? `${r.by_username || ""} · ${new Date(r.updated_at).toLocaleString("tr-TR", { timeZone: TZ })} ${r.note || ""}` : "";
                  return (
                    <td key={d} className={c} title={tip} onClick={() => !readOnly && setDlg({ date: d, slot: si })}>
                      {r && <>{r.apt}{r.status === "katilmadi" && <><br /><small>katılmadı</small></>}</>}
                    </td>
                  );
                })}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <p className="mu">Bu hafta dolu: {filled}/63 (%{Math.round((filled / 63) * 100)}) {status && <> · {status}</>}</p>
      <div className="note">Eşit kullanım hakkı için her daire haftada 1 padel ve 2 tenis kortu rezervasyonu yapabilir. İptal edilmeden katılım sağlanmayan rezervasyonlarda sistem 7 gün boyunca yeniden rezervasyon yapılmasına izin vermez.</div>

      {dlg && <CellDialog key={`${court}${dlg.date}${dlg.slot}`} court={court} cell={dlg} rec={live[`${court}|${dlg.date}|${dlg.slot}`]} apts={apts} me={me} onClose={() => setDlg(null)} onDone={() => { setDlg(null); load(); }} />}
      {showReport && <Report rows={rows} mon={mon} onClose={() => setShowReport(false)} />}
      {showLog && <LogView onClose={() => setShowLog(false)} />}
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
        <b>{COURTS[court]} · {trDate(date)} · {SL[slot]}</b>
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
          {showCancel && <button disabled={busy} onClick={() => setSt("iptal")}>İptal et</button>}
          {showNoShow && <button disabled={busy} onClick={() => setSt("katilmadi")}>Katılmadı</button>}
          {showUndo && <button disabled={busy} onClick={() => setSt("aktif")}>Katılmadı işaretini geri al</button>}
          {showDelete && <button disabled={busy} onClick={() => window.confirm("Kayıt kalıcı olarak silinsin mi?") && run("court_delete", { p_id: rec.id })}>Sil</button>}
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
  useEffect(() => { list(); /* eslint-disable-next-line */ }, []);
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

/* ---------- Stil: yalnızca .ct altında. İlk satırdaki var(--bg), var(--card)… ana uygulamanın globals.css değişkenleridir;
   adlar farklıysa yalnızca o satırı düzeltin (yedek renkler koyu temadır). ---------- */
function Css() {
  return <style>{`
.ct{--ctbg:var(--bg,#10151c);--ctcard:var(--card,#1a212b);--cttx:var(--text,#e8ecf2);--ctmu:var(--muted,#98a3b3);--ctbd:var(--border,#2d3744);--ctac:var(--accent,#5b8fe0);--cthd:#24457d;--ctok:#1f3552;--ctblk:#4a2326;--ctblkt:#ff9a9a;--ctns:#5a3b12;--ctwarn:#3d3414;--ctwarnt:#f0d27a;color:var(--cttx);font-size:15px;line-height:1.4}
.ct *{box-sizing:border-box}.ct h2{font-size:18px;margin:0}.ct h3{margin:14px 0 6px;font-size:14px}
.ct .bar{display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin-bottom:10px}.ct .sp{flex:1}.ct .mu{color:var(--ctmu);font-size:13px}
.ct button,.ct input,.ct select{font:inherit;color:var(--cttx)}
.ct button{background:var(--ctcard);border:1px solid var(--ctbd);border-radius:8px;padding:7px 12px;cursor:pointer}
.ct button.on,.ct button.pri{background:var(--ctac);border-color:var(--ctac);color:#fff}.ct button:disabled{opacity:.5}
.ct input,.ct select{background:var(--ctcard);border:1px solid var(--ctbd);border-radius:8px;padding:7px 10px;width:100%}
.ct .wrap{overflow-x:auto;border:1px solid var(--ctbd);border-radius:10px;background:var(--ctcard)}
.ct table{border-collapse:collapse;width:100%;min-width:720px}
.ct th,.ct td{border:1px solid var(--ctbd);text-align:center;padding:8px 4px;font-size:14px}
.ct th{background:var(--cthd);color:#fff;font-weight:600}.ct th small{display:block;font-weight:400;opacity:.85}
.ct td.t{font-weight:600;white-space:nowrap;padding:8px}.ct td.c{cursor:pointer;height:44px}.ct td.c:hover{outline:2px solid var(--ctac);outline-offset:-2px}
.ct td.r{background:var(--ctok);font-weight:600}.ct td.b{background:var(--ctblk);color:var(--ctblkt);font-weight:600}.ct td.n{background:var(--ctns);font-weight:600}.ct td.hl{outline:3px solid #f5a623;outline-offset:-3px}
.ct .note{margin-top:10px;padding:10px 12px;background:var(--ctwarn);color:var(--ctwarnt);border-radius:8px;font-size:13px}
.ct .mask{position:fixed;inset:0;background:rgba(0,0,0,.55);display:none;align-items:center;justify-content:center;padding:16px;z-index:100}
.ct .mask.show{display:flex}.ct .dlg{background:var(--ctcard);border:1px solid var(--ctbd);border-radius:12px;padding:16px;width:100%;max-width:400px;max-height:92vh;overflow:auto}
.ct .dlg label{display:block;margin:10px 0 4px;font-size:13px;color:var(--ctmu)}.ct .row{display:flex;gap:8px;margin-top:14px;flex-wrap:wrap}
.ct .warn{margin-top:10px;padding:8px 10px;background:var(--ctwarn);color:var(--ctwarnt);border-radius:8px;font-size:13px}
.ct .ar button{display:block;width:100%;text-align:left;margin-top:4px}.ct .sel{margin-top:6px;font-weight:600}
.ct .big{max-width:860px}.ct .big table{min-width:560px}.ct .big td,.ct .big th{font-size:12px;padding:5px;text-align:left}
.ct .flt{display:flex;gap:6px;flex-wrap:wrap}.ct .flt>*{width:auto;flex:1 1 120px}
`}</style>;
}
