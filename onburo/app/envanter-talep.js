'use client';
/* Envanter > Talep (haftalık ve ek depo talebi) ve Teslim (imzalı belgeyle teslim alma).
   Talebi yalnız yönetim açar / iptal eder; bellteam görür ve teslim alır. Kurallar v86'da da zorunlu */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { haftaSecenekleri, eskiBekleyenHaftalar, beklenenGiris, sayanEldeki, oneri, paketKati, sayimdaEksik } from '../lib/envanter/hesap';
import { compressJpeg } from '../lib/image';
import { todayStr, addDays, fmtD, fmtDT } from '../lib/util';
import { useLoad, Loaded, fetchAll } from './data';
import { Modal, Field, Empty, Msg, ask, toast, errText } from './ui';
import { EKIPLER } from './envanter-urun';
import { useAyrilmaKorumasi } from './ayrilma';

export const haftaAdi = h => `${fmtD(h)} – ${fmtD(addDays(h, 6))} haftası`;
export const talepAdi = t => t.tur === 'ek' ? 'Ek talep' : 'Haftalık talep';
const TALEP_SELECT = '*, env_talep_satir(urun_id, talep, gelen, env_urun(ad, paket))';
const tamSayi = v => /^\d{1,9}$/.test(v.trim());
const sirali = satirlar => [...satirlar].sort((a, b) => a.env_urun.ad.localeCompare(b.env_urun.ad, 'tr'));

// Talep satırlarını doğrular: { satirlar } (0'lar dahil) ya da { hata }. deger(u) kutudaki metin
function talepSatirlari(urunler, deger) {
  const bos = urunler.filter(u => !deger(u).trim());
  if (bos.length) return { hata: `Miktar boş: ${bos.map(u => u.ad).join(', ')}. Beklenen girişi ya da miktarı yazın (istenmiyorsa 0).` };
  const hatali = urunler.filter(u => !tamSayi(deger(u)) || !paketKati(Number(deger(u)), u.paket));
  if (hatali.length) return { hata: `Miktar paket adedinin katı olmalı: ${hatali.map(u => `${u.ad} (paket ${u.paket})`).join(', ')}.` };
  const satirlar = urunler.map(u => ({ urun_id: u.id, ad: u.ad, talep: Number(deger(u)) }));
  if (!satirlar.some(x => x.talep > 0)) return { hata: 'Talep boş: en az bir üründe miktar 0’dan büyük olmalı.' };
  return { satirlar };
}

async function kopyala(satirlar) {
  const metin = satirlar.filter(x => x.talep > 0).map(x => `${x.ad}: ${x.talep}`).join('\n');
  try {
    await navigator.clipboard.writeText(metin);
    toast('Liste kopyalandı.');
  } catch {
    toast('Liste kopyalanamadı. Tarayıcının pano iznini kontrol edin.', { error: true });
  }
}

const talepAc = (hafta, tur, giris, pay, satirlar) => supabase.rpc('env_talep_ac', {
  p_hafta: hafta, p_tur: tur, p_giris: giris, p_pay: pay,
  p_satirlar: satirlar.map(x => ({ urun_id: x.urun_id, talep: x.talep }))
});

/* ---------- Talep ---------- */
// Sayım ve talebin haftası elle seçilir. kirliRef: yazılıp kaydedilmemiş bilgi varsa hafta değişmeden önce sorulur
export function HaftaSecimi({ value, onChange, kirliRef, talepler = [] }) {
  const sec = async h => {
    if (h === value) return;
    if (kirliRef.current && !(await ask({ title: 'Kaydedilmemiş bilgi var', body: 'Hafta değişirse yazdıklarınız silinir.', confirm: 'Haftayı değiştir', cancel: 'Düzenlemeye dön', danger: true }))) return;
    onChange(h);
  };
  const secenekler = haftaSecenekleri(todayStr());
  const bekliyor = h => talepler.some(t => t.hafta === h && !t.teslim_at) ? ' · teslim bekliyor' : '';
  const ad = h => `${fmtD(h)} – ${fmtD(addDays(h, 6))}${bekliyor(h)}`;
  return (
    <Field label="Hafta">
      <select value={value} onChange={e => sec(e.target.value)}>
        <option value="">Hafta seçin</option>
        <option value={secenekler[0]}>Bu hafta · {ad(secenekler[0])}</option>
        <option value={secenekler[1]}>Sonraki hafta · {ad(secenekler[1])}</option>
        {eskiBekleyenHaftalar(talepler, secenekler).map(h => <option key={h} value={h}>{ad(h)}</option>)}
      </select>
    </Field>
  );
}

// Yazılmış bilgi var mı bilgisini hafta seçicisine bildirir
export function useKirliBildir(kirliRef, deger) {
  useEffect(() => {
    kirliRef.current = deger;
    return () => { kirliRef.current = false; };
  }, [kirliRef, deger]);
}

// Bu ve sonraki haftanın talepleri + hâlâ teslim bekleyenler (hafta listesi de bundan kurulur)
async function loadTalepler() {
  const talep = await supabase.from('env_talep').select(TALEP_SELECT).or(`hafta.in.(${haftaSecenekleri(todayStr()).join(',')}),teslim_at.is.null`).order('created_at');
  if (talep.error) throw talep.error;
  return talep.data;
}

// Seçili haftanın sayımı ve rezervasyonu yalnız talebi açan yönetime yüklenir
// (bellteam RLS gereği başka departmanın sayımını okuyamaz; öneri hesaplayamaz)
async function loadOneri(hafta) {
  if (!hafta) return null;
  const [urun, sayim, satir, rez] = await Promise.all([
    supabase.from('env_urun').select('*').eq('aktif', true).order('ad'),
    supabase.from('env_sayim').select('ekip').eq('hafta', hafta),
    supabase.from('env_sayim_satir').select('urun_id,ekip,adet').eq('hafta', hafta),
    fetchAll(() => supabase.from('hotel_reservations').select('id,arrival,adults,children').eq('week_start', hafta))
  ]);
  const error = urun.error || sayim.error || satir.error;
  if (error) throw error;
  return { urunler: urun.data, sayimlar: sayim.data, satirlar: satir.data, giris: beklenenGiris(rez, hafta) };
}

export function TalepTab({ c, secilen, haftaSec, kirliRef }) {
  const liste = useLoad(loadTalepler, c.ver, [], []);
  // Yeni talep yalnız bu ya da sonraki hafta için açılır; eski haftalar görüntüleme / iptal içindir
  const secenekler = haftaSecenekleri(todayStr());
  const hafta = [...secenekler, ...eskiBekleyenHaftalar(liste.data, secenekler)].includes(secilen) ? secilen : '';
  const acilir = secenekler.includes(hafta);
  const s = useLoad(() => loadOneri(c.isMgr && acilir ? hafta : ''), c.ver, [hafta, c.isMgr], null);
  const [ek, setEk] = useState(false);
  const d = s.data;
  const talepler = liste.data.filter(t => t.hafta === hafta);
  const haftalik = talepler.find(t => t.tur === 'haftalik');

  const iptal = async t => {
    if (!(await ask({ title: `${talepAdi(t)} iptal edilsin mi?`, body: `${haftaAdi(t.hafta)} talebi silinir.`, confirm: 'İptal et', cancel: 'Vazgeç', danger: true }))) return;
    const { error } = await supabase.rpc('env_talep_iptal', { p_id: t.id });
    if (error) toast(errText(error), { error: true }); else toast('Talep iptal edildi.');
    c.bump();
  };

  return (<>
    <div className="toolbar">
      <HaftaSecimi value={hafta} onChange={haftaSec} kirliRef={kirliRef} talepler={liste.data} />
      {c.isMgr && !c.preview && <button type="button" className="btn ghost" disabled={!d?.urunler.length} onClick={() => setEk(true)}>Ek talep</button>}
    </div>
    <Loaded s={liste}>
      {!hafta ? <Empty title="Haftayı seçin">Talepleri görmek için yukarıdan hafta seçin.</Empty> : (<>
        {c.isMgr && acilir && <Loaded s={s}>{d && !haftalik && <HaftalikForm key={hafta} c={c} hafta={hafta} d={d} kirliRef={kirliRef} />}</Loaded>}
        {!c.isMgr && !talepler.length && <Empty title="Henüz talep yok">Yönetim talebi açınca burada görünür.</Empty>}
        {talepler.map(t => <TalepKarti key={t.id} c={c} t={t} onIptal={c.isMgr && !c.preview && !t.teslim_at ? () => iptal(t) : null} />)}
      </>)}
    </Loaded>
    {ek && hafta && d && !c.preview && (
      <Modal title="Ek talep" subtitle={haftaAdi(hafta)} onClose={() => setEk(false)}>
        <EkForm hafta={hafta} urunler={d.urunler} onCancel={() => setEk(false)} onSaved={() => { setEk(false); toast('Ek talep açıldı.'); c.bump(); }} />
      </Modal>)}
  </>);
}

// Açılmış talep: yalnız görüntüleme, kopyalama ve (teslim alınmadıysa) iptal
function TalepKarti({ c, t, onIptal }) {
  const satirlar = sirali(t.env_talep_satir);
  return (
    <section className="card">
      <h3>{talepAdi(t)} <span className={`badge ${t.teslim_at ? 'is-ok' : 'is-info'}`}>{t.teslim_at ? 'Teslim alındı' : 'Teslim bekliyor'}</span></h3>
      <p className="meta">{haftaAdi(t.hafta)} · Açıldı: {fmtDT(t.created_at)}{c.names[t.created_by] ? ` · ${c.names[t.created_by]}` : ''}
        {t.giris !== null && ` · Beklenen giriş ${t.giris}, pay ${t.pay ?? 0}`}</p>
      <table className="rtable">
        <thead><tr><th>Ürün</th><th>Talep</th><th>Gelen</th></tr></thead>
        <tbody>{satirlar.map(x => (
          <tr key={x.urun_id}>
            <td className="lead">{x.env_urun.ad}</td>
            <td data-label="Talep">{x.talep}</td>
            <td data-label="Gelen">{x.gelen ?? '—'}{x.gelen !== null && x.gelen < x.talep && <> <span className="badge is-late">Eksik {x.talep - x.gelen}</span></>}</td>
          </tr>))}
        </tbody>
      </table>
      <div className="actions">
        <button type="button" className="btn ghost sm" onClick={() => kopyala(satirlar.map(x => ({ ad: x.env_urun.ad, talep: x.talep })))}>Listeyi kopyala</button>
        {onIptal && <button type="button" className="btn ghost sm" onClick={onIptal}>İptal et</button>}
      </div>
    </section>
  );
}

function HaftalikForm({ c, hafta, d, kirliRef }) {
  const [girisYazi, setGiris] = useState(null); // null: rezervasyon listesinden gelen değer
  const [payYazi, setPay] = useState('');
  const [yazilan, setYazilan] = useState({}); // elle değişen miktarlar; gerisi öneri
  const [msg, setMsg] = useState('');
  const [busy, setBusy] = useState(false);
  const temizle = () => { setGiris(null); setPay(''); setYazilan({}); setMsg(''); };
  const otomatikGiris = d.giris === null ? '' : String(d.giris);
  const giris = girisYazi ?? otomatikGiris;
  const girisSayi = tamSayi(giris) ? Number(giris) : null;
  const paySayi = tamSayi(payYazi) ? Number(payYazi) : 0;
  const eldeki = sayanEldeki(d.urunler, d.satirlar);
  const oneriler = new Map(d.urunler.map(u => [u.id, oneri(u, { eldeki: eldeki.get(u.id) || 0, giris: girisSayi, pay: paySayi })]));
  const onerilen = u => String(oneriler.get(u.id) ?? '');
  const deger = u => yazilan[u.id] ?? onerilen(u);
  const degisti = giris !== otomatikGiris || payYazi !== '' || d.urunler.some(u => deger(u) !== onerilen(u));
  useAyrilmaKorumasi(degisti, temizle);
  useKirliBildir(kirliRef, degisti);
  const saymayan = Object.keys(EKIPLER).filter(e => d.urunler.some(u => u.ekipler.includes(e)) && !d.sayimlar.some(x => x.ekip === e));

  const eksikUrun = sayimdaEksik(d.urunler, d.sayimlar, d.satirlar);

  const hazirla = () => {
    if (giris.trim() && girisSayi === null) return { hata: 'Beklenen giriş tam sayı olmalı.' };
    if (payYazi.trim() && !tamSayi(payYazi)) return { hata: 'Pay tam sayı olmalı.' };
    return talepSatirlari(d.urunler, deger);
  };
  const listele = () => {
    const { satirlar, hata } = hazirla();
    setMsg(hata || '');
    if (satirlar) kopyala(satirlar);
  };
  const ac = async e => {
    e.preventDefault();
    if (c.preview) return;
    const { satirlar, hata } = hazirla();
    setMsg(hata || '');
    if (!satirlar) return;
    setBusy(true); // onay sorulurken ikinci dokunuş işlenmez
    const onay = await ask({
      title: 'Talep açıldı olarak kaydedilsin mi?',
      body: `${satirlar.filter(x => x.talep > 0).length} ürün.${saymayan.length ? ` Sayımı eksik: ${saymayan.map(e2 => EKIPLER[e2]).join(', ')}.` : ''} PMS'te talebi açtıktan sonra onaylayın.`,
      confirm: 'Talep açıldı', cancel: 'Vazgeç'
    });
    if (!onay) return setBusy(false);
    const { error } = await talepAc(hafta, 'haftalik', girisSayi, paySayi, satirlar);
    setBusy(false);
    // Başkası açtıysa bump formu kaldırır: hata bu yüzden yalnız toast ile gösterilir
    if (error) toast(errText(error), { error: true });
    else { temizle(); toast('Talep kaydedildi.'); }
    c.bump(); // hata "zaten açıldı" ya da "liste değişti" olabilir: ekran her durumda yenilenir
  };

  if (!d.urunler.length) return <Empty title="Aktif ürün yok">Önce Ürünler sekmesinden ürün ekleyin.</Empty>;
  return (
    <form className="card" onSubmit={ac} noValidate>
      <h3>Haftalık talep</h3>
      {saymayan.length > 0 && <div className="notice is-warn" role="alert">Sayımı eksik: {saymayan.map(e => EKIPLER[e]).join(', ')}. Bu departmanların eldeki adedi hesaba katılmadı; yine de devam edebilirsiniz.</div>}
      {eksikUrun.length > 0 && <div className="notice is-warn" role="alert">Sayımda olmayan ürün: {eksikUrun.map(x => `${x.urun.ad} (${x.ekipler.map(e => EKIPLER[e]).join(', ')})`).join(', ')}. Departman saydı ama bu ürünün adedi yok; eldeki toplam eksik olabilir.</div>}
      <div className="grid">
        <Field label="Beklenen giriş" hint={d.giris === null ? 'Bu haftanın rezervasyon listesi yüklü değil. Beklenen girişi yazın.' : 'Rezervasyon listesinden (yetişkin + çocuk).'}>
          <input inputMode="numeric" autoComplete="off" maxLength={9} disabled={busy || c.preview} value={giris} onChange={e => { setGiris(e.target.value); setMsg(''); }} />
        </Field>
        <Field label="Pay" hint="Girişe eklenecek haftalık fazlalık.">
          <input inputMode="numeric" autoComplete="off" maxLength={9} disabled={busy || c.preview} value={payYazi} onChange={e => { setPay(e.target.value); setMsg(''); }} />
        </Field>
      </div>
      <table className="rtable">
        <thead><tr><th>Ürün</th><th>Eldeki toplam</th><th>Talep</th></tr></thead>
        <tbody>{d.urunler.map(u => (
          <tr key={u.id}>
            <td className="lead">{u.ad}{u.paket > 1 && <span className="meta"> · paket {u.paket}</span>}</td>
            <td data-label="Eldeki toplam">{eldeki.get(u.id) ?? '—'}</td>
            <td data-label="Talep"><input className="num" inputMode="numeric" autoComplete="off" maxLength={9} disabled={busy || c.preview} aria-label={`${u.ad}: talep miktarı`}
              value={deger(u)} onChange={e => { setYazilan(x => ({ ...x, [u.id]: e.target.value })); setMsg(''); }} /></td>
          </tr>))}
        </tbody>
      </table>
      <Msg>{msg}</Msg>
      <div className="actions">
        {!c.preview && <button className="btn" disabled={busy}>Talep açıldı</button>}
        <button type="button" className="btn ghost" onClick={listele}>Listeyi kopyala</button>
      </div>
    </form>
  );
}

// Plan dışı talep: ürün ve miktar elle; boş bırakılan ürün istenmez
function EkForm({ hafta, urunler, onCancel, onSaved }) {
  const [yazilan, setYazilan] = useState({});
  const [msg, setMsg] = useState('');
  const [busy, setBusy] = useState(false);
  useAyrilmaKorumasi(Object.values(yazilan).some(v => v.trim()), () => setYazilan({}));
  const submit = async e => {
    e.preventDefault();
    const secilen = urunler.filter(u => yazilan[u.id]?.trim());
    if (!secilen.length) return setMsg('En az bir ürün için miktar yazın.');
    const { satirlar, hata } = talepSatirlari(secilen, u => yazilan[u.id]);
    if (hata) return setMsg(hata);
    setBusy(true); setMsg('');
    const { error } = await talepAc(hafta, 'ek', null, null, satirlar);
    setBusy(false);
    if (error) return setMsg(errText(error));
    onSaved();
  };
  return (
    <form onSubmit={submit} noValidate>
      <table className="rtable">
        <thead><tr><th>Ürün</th><th>Miktar</th></tr></thead>
        <tbody>{urunler.map(u => (
          <tr key={u.id}>
            <td className="lead">{u.ad}{u.paket > 1 && <span className="meta"> · paket {u.paket}</span>}</td>
            <td data-label="Miktar"><input className="num" inputMode="numeric" autoComplete="off" maxLength={9} disabled={busy} aria-label={`${u.ad}: miktar`}
              value={yazilan[u.id] || ''} onChange={e => { setYazilan(x => ({ ...x, [u.id]: e.target.value })); setMsg(''); }} /></td>
          </tr>))}
        </tbody>
      </table>
      <Msg>{msg}</Msg>
      <div className="actions">
        <button className="btn" disabled={busy}>Ek talep aç</button>
        <button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button>
      </div>
    </form>
  );
}

/* ---------- Teslim ---------- */
const loadBekleyen = async () => {
  const { data, error } = await supabase.from('env_talep').select(TALEP_SELECT).is('teslim_at', null).order('created_at');
  if (error) throw error;
  return data;
};

// Belgeyi depoya yükler (resim küçültülür, PDF olduğu gibi); yol: <talep id>/<zaman>.jpg|pdf
async function belgeYukle(talepId, dosya) {
  const pdf = dosya.type === 'application/pdf';
  if (!pdf && !dosya.type.startsWith('image/')) throw new Error('Belge fotoğraf ya da PDF olmalı.');
  if (pdf && dosya.size > 5 * 1024 * 1024) throw new Error('PDF en çok 5 MB olabilir.');
  let govde = dosya;
  if (!pdf) {
    try { govde = await compressJpeg(dosya); } catch { throw new Error('Fotoğraf okunamadı ya da çok büyük. JPEG veya PDF deneyin.'); }
  }
  const yol = `${talepId}/${Date.now()}.${pdf ? 'pdf' : 'jpg'}`;
  const { error } = await supabase.storage.from('envanter-belge').upload(yol, govde, { contentType: pdf ? 'application/pdf' : 'image/jpeg' });
  if (error) throw error;
  return yol;
}

export function TeslimTab({ c }) {
  const s = useLoad(loadBekleyen, c.ver, []);
  // Tüm kartların yazılanları burada: tek ayrılma koruması
  const [yazilan, setYazilan] = useState({}); // `talep|urun` -> gelen
  const [dosyalar, setDosyalar] = useState({}); // talep id -> File
  const degisen = s.data.some(t => t.env_talep_satir.some(x => (yazilan[`${t.id}|${x.urun_id}`] ?? String(x.talep)) !== String(x.talep)));
  useAyrilmaKorumasi(degisen || s.data.some(t => dosyalar[t.id]), () => { setYazilan({}); setDosyalar({}); });
  const teslimEdildi = id => {
    setYazilan(x => Object.fromEntries(Object.entries(x).filter(([k]) => !k.startsWith(`${id}|`))));
    setDosyalar(x => ({ ...x, [id]: null }));
    s.setData(ts => ts.filter(t => t.id !== id));
  };
  return (
    <Loaded s={s}>
      {!s.data.length ? <Empty title="Bekleyen talep yok">Açılan talepler teslim alınana kadar burada görünür.</Empty>
        : s.data.map(t => <TeslimKarti key={t.id} c={c} t={t} yazilan={yazilan} setYazilan={setYazilan}
          dosya={dosyalar[t.id]} setDosya={f => setDosyalar(x => ({ ...x, [t.id]: f }))} onDone={() => teslimEdildi(t.id)} />)}
    </Loaded>
  );
}

function TeslimKarti({ c, t, yazilan, setYazilan, dosya, setDosya, onDone }) {
  const [msg, setMsg] = useState('');
  const [busy, setBusy] = useState(false);
  const satirlar = sirali(t.env_talep_satir);
  const deger = x => yazilan[`${t.id}|${x.urun_id}`] ?? String(x.talep);

  const onayla = async e => {
    e.preventDefault();
    if (c.preview) return;
    const hatali = satirlar.filter(x => !tamSayi(deger(x)));
    if (hatali.length) return setMsg(`Gelen adedi yazın (gelmediyse 0): ${hatali.map(x => x.env_urun.ad).join(', ')}.`);
    if (!dosya) return setMsg('İmzalı teslim belgesini seçin.');
    setBusy(true); setMsg('');
    try {
      const yol = await belgeYukle(t.id, dosya);
      const { error } = await supabase.rpc('env_teslim_al', {
        p_id: t.id, p_belge: yol,
        p_satirlar: satirlar.map(x => ({ urun_id: x.urun_id, gelen: Number(deger(x)) }))
      });
      if (error) throw error;
      toast('Teslim alındı.'); onDone();
    } catch (err) {
      // Başkası teslim aldıysa bump kartı kaldırır: hata bu yüzden yalnız toast ile gösterilir
      toast(errText(err), { error: true });
    }
    setBusy(false);
    c.bump(); // hata "zaten teslim alındı" olabilir: liste her durumda yenilenir
  };

  return (
    <form className="card" onSubmit={onayla} noValidate>
      <h3>{talepAdi(t)}</h3>
      <p className="meta">{haftaAdi(t.hafta)} · Açıldı: {fmtDT(t.created_at)}</p>
      <table className="rtable">
        <thead><tr><th>Ürün</th><th>İstenen</th><th>Gelen</th></tr></thead>
        <tbody>{satirlar.map(x => {
          const az = tamSayi(deger(x)) && Number(deger(x)) < x.talep;
          return (
            <tr key={x.urun_id}>
              <td className="lead">{x.env_urun.ad}{az && <> <span className="badge is-late">Eksik {x.talep - Number(deger(x))}</span></>}</td>
              <td data-label="İstenen">{x.talep}</td>
              <td data-label="Gelen"><input className="num" inputMode="numeric" autoComplete="off" maxLength={9} disabled={busy || c.preview} aria-label={`${x.env_urun.ad}: gelen adet`}
                value={deger(x)} onChange={e => { setYazilan(y => ({ ...y, [`${t.id}|${x.urun_id}`]: e.target.value })); setMsg(''); }} /></td>
            </tr>);
        })}
        </tbody>
      </table>
      {!c.preview && <>
        <Field label="İmzalı teslim belgesi" hint="Fotoğraf ya da PDF." required>
          <input type="file" accept="image/*,application/pdf" disabled={busy} onChange={e => { setDosya(e.target.files[0] || null); setMsg(''); }} />
        </Field>
        <Msg>{msg}</Msg>
        <div className="actions"><button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Teslim al'}</button></div>
      </>}
    </form>
  );
}
