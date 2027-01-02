'use client';
/* Eğitim: ders okuma, alt bölüm soruları ve bölüm testi (personel). Doğru cevap tarayıcıya gönderilmez: soruyu, cevabı ve notu veritabanı
   denetler (egitim_soru_cevapla, egitim_test_gonder). Hiçbir yerde "tamam" düğmesiyle ders bitmez; alt bölüm yalnızca soruların tamamı
   doğru cevaplanınca, bölüm yalnızca test geçilip mentor onaylayınca biter. Düğmeler işlem sırasında kapanır (çift tıklama).
   Tekrar eğitimi (4. aşama) aynı ekranları kullanır: isteğe bağlı ctx = { atamaId, hrefs } verilirse atama ve bağlantılar oradan gelir (tekrar
   ataması mentor onayı istemez; test geçilince kapanır). ctx yoksa bugünkü davranış: atamamiGetir() ve egitimHref. */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { altBolumler, ders as dersGetir, soruSonraki, soruCevapla, testBaslat, testGonder, rpcHata } from '../lib/egitim/api';
import { GECME_NOTU } from '../lib/egitim/durum';
import { egitimHref } from '../lib/egitim/route';
import { sonrakiTekrarMetni } from '../lib/egitim/tekrar';
import { useLoad, Loaded, PageHead } from './data';
import { Msg, ask, toast } from './ui';
import { Blocks } from './wikiblocks';
import { FeedbackSheet } from './wikifeedback';
import { atamamiGetir, GeriBaglantisi } from './egitimortak';

/* ---------- Ders ve alt bölüm soruları ---------- */

const SECENEK_HARFI = (i) => String.fromCharCode(65 + i);

function Secenekler({ soru, secim, onSec, bitti, dogru, yanlisSecilen }) {
  return (
    <fieldset className="eg-sorusec" disabled={bitti}>
      <legend className="eg-soru-metin">{soru.metin}</legend>
      {soru.secenekler.map((o, i) => {
        const sinif = bitti
          ? (dogru === o.id ? ' is-dogru' : yanlisSecilen === o.id ? ' is-yanlis' : '')
          : (secim === o.id ? ' is-secili' : '');
        return (
          <label key={o.id} className={`eg-sec${sinif}`}>
            <input type="radio" name={`soru-${soru.id}`} checked={secim === o.id} onChange={() => onSec(o.id)} />
            <span className="eg-sec-harf" aria-hidden="true">{SECENEK_HARFI(i)}</span>
            <span>{o.metin}</span>
          </label>
        );
      })}
    </fieldset>
  );
}

function SoruAkisi({ assignmentId, subsectionId, bolumId, hrefs }) {
  const [d, setD] = useState({ faz: 'yukleniyor' }); // yukleniyor | soru | sonuc | bitti | hata
  const [secim, setSecim] = useState('');
  const [busy, setBusy] = useState(false);

  async function getir() {
    setBusy(true);
    try {
      const r = await soruSonraki({ db: supabase, assignmentId, subsectionId });
      setSecim('');
      setD(r.bitti ? { faz: 'bitti' } : { faz: 'soru', soru: r.soru, kalan: r.kalan, toplam: r.toplam });
    } catch (e) { setD({ faz: 'hata', mesaj: rpcHata(e) }); } finally { setBusy(false); }
  }
  useEffect(() => { getir(); }, []); // eslint-disable-line react-hooks/exhaustive-deps, react-hooks/set-state-in-effect -- veri yükleme; sonuç state’e yazılır

  async function cevapla() {
    if (busy || !secim || d.faz !== 'soru') return;
    setBusy(true);
    try {
      const sonuc = await soruCevapla({ db: supabase, assignmentId, questionId: d.soru.id, optionId: secim });
      setD({ ...d, faz: 'sonuc', sonuc, secilen: secim });
    } catch (e) { toast(rpcHata(e), { error: true }); } finally { setBusy(false); }
  }

  if (d.faz === 'yukleniyor') return <div className="skeletons" role="status"><span className="sr">Soru yükleniyor…</span><div className="skeleton" /></div>;
  if (d.faz === 'hata') {
    return (
      <div>
        <Msg>{d.mesaj}</Msg>
        <div className="eg-eylem"><button type="button" className="btn" disabled={busy} onClick={getir}>Tekrar dene</button><a className="btn ghost" href={hrefs.bolum(bolumId)}>Bölüme dön</a></div>
      </div>
    );
  }
  if (d.faz === 'bitti') {
    return (
      <div className="eg-sonuc is-dogru" role="status">
        <b>Bu alt bölümün sorularını tamamladınız.</b>
        <p>Bölüm sayfasında sıradaki alt bölüm veya bölüm testi görünür.</p>
        <div className="eg-eylem"><a className="btn" href={hrefs.bolum(bolumId)}>Bölüme dön</a></div>
      </div>
    );
  }
  const sonuc = d.faz === 'sonuc' ? d.sonuc : null;
  const yuzde = d.toplam > 0 ? Math.round(((d.toplam - d.kalan) / d.toplam) * 100) : 0;
  const dogruMetin = sonuc && !sonuc.dogru ? (d.soru.secenekler.find((o) => o.id === sonuc.dogru_secenek) || {}).metin : null;
  return (
    <div className="eg-soru-kart">
      <p className="meta eg-ilerleme-metin">{d.toplam - d.kalan} / {d.toplam} doğru</p>
      <div className="eg-bar" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={yuzde} aria-label="Alt bölüm ilerlemesi"><i style={{ width: `${yuzde}%` }} /></div>
      <Secenekler soru={d.soru} secim={secim} onSec={setSecim} bitti={!!sonuc} dogru={sonuc ? sonuc.dogru_secenek || secim : null} yanlisSecilen={sonuc && !sonuc.dogru ? d.secilen : null} />
      {sonuc && (
        <div className={`eg-sonuc ${sonuc.dogru ? 'is-dogru' : 'is-yanlis'}`} role="status">
          {sonuc.dogru
            ? <b>Doğru.</b>
            : <><b>Yanlış.</b><p>Doğru cevap: <b>{dogruMetin}</b></p><p className="meta">Bu soru, alt bölümün sonunda tekrar sorulacak.</p></>}
        </div>
      )}
      <div className="eg-eylem">
        {sonuc
          ? <button type="button" className="btn" disabled={busy} onClick={getir}>{sonuc.alt_bolum_bitti ? 'Bitir' : 'Devam'}</button>
          : <button type="button" className="btn" disabled={busy || !secim} onClick={cevapla}>{busy ? 'Kontrol ediliyor…' : 'Cevabı gönder'}</button>}
      </div>
    </div>
  );
}

function DersIcerigi({ d, atamaId, onizleme, hrefs }) {
  const [asama, setAsama] = useState('oku'); // oku | soru
  const [bildir, setBildir] = useState(false);
  return (
    <>
      <GeriBaglantisi href={hrefs.bolum(d.bolum_id)}>Bölüme dön</GeriBaglantisi>
      <PageHead page="egitim" title={d.baslik} />
      {asama === 'oku'
        ? (
          <>
            <Blocks blocks={d.bloklar} bucket="egitim-foto" />
            <div className="eg-eylem">
              <button type="button" className="btn" onClick={() => setAsama('soru')}>Sorulara geç</button>
            </div>
          </>
        )
        : (
          <>
            <SoruAkisi assignmentId={atamaId} subsectionId={d.id} bolumId={d.bolum_id} hrefs={hrefs} />
            <div className="eg-eylem"><button type="button" className="btn ghost sm" onClick={() => setAsama('oku')}>Dersi tekrar oku</button></div>
          </>
        )}
      <div className="eg-eylem eg-bildir">
        <button type="button" className="btn ghost sm" disabled={onizleme} onClick={() => setBildir(true)}>Bu bilgi yanlış / anlamadım</button>
      </div>
      {bildir && <FeedbackSheet ders={{ id: d.id, title: d.baslik }} onClose={() => setBildir(false)} />}
    </>
  );
}

export function EgitimDers({ c, id, ctx }) {
  const hrefs = ctx ? ctx.hrefs : egitimHref;
  const s = useLoad(async () => {
    const atamaId = ctx ? ctx.atamaId : (await atamamiGetir()).assignment_id;
    return { atamaId, d: await dersGetir({ db: supabase, assignmentId: atamaId, subsectionId: id }) };
  }, c.ver, [id, ctx ? ctx.atamaId : null], null);
  return (
    <>
      {!s.data && <><GeriBaglantisi href={hrefs.home} /><PageHead page="egitim" title="Ders" /></>}
      <Loaded s={s}>
        {s.data && <DersIcerigi key={id} d={s.data.d} atamaId={s.data.atamaId} onizleme={c.preview} hrefs={hrefs} />}
      </Loaded>
    </>
  );
}

/* ---------- Bölüm testi ---------- */

const KAYIT = (testId) => `egitim-test:${testId}`;
function kayitOku(testId) {
  try { const v = JSON.parse(window.sessionStorage.getItem(KAYIT(testId)) || 'null'); return v && typeof v === 'object' ? v : null; } catch { return null; }
}
function kayitYaz(testId, deger) { try { window.sessionStorage.setItem(KAYIT(testId), JSON.stringify(deger)); } catch { /* yoksay: yalnızca kolaylık */ } }
function kayitSil(testId) { try { window.sessionStorage.removeItem(KAYIT(testId)); } catch { /* yoksay */ } }

function TestSonucu({ sonuc, bolumId, hrefs }) {
  if (sonuc.gecti && sonuc.tekrar_bitti) {
    // Tekrar testi geçildi: atama aynı işlemde kapandı; mentor onayı yoktur, bölüme dönülecek bir atama kalmadı
    return (
      <div className="eg-sonuc is-dogru" role="status">
        <b>Testi geçtiniz.</b>
        <p className="eg-puan">{sonuc.puan} puan</p>
        <p>{sonrakiTekrarMetni(sonuc.sonraki_tekrar)}</p>
        <div className="eg-eylem"><a className="btn" href={hrefs.home}>Eğitimim</a></div>
      </div>
    );
  }
  return sonuc.gecti
    ? (
      <div className="eg-sonuc is-dogru" role="status">
        <b>Testi geçtiniz.</b>
        <p className="eg-puan">{sonuc.puan} puan</p>
        <p>Mentor onayı bekleniyor. Mentorunuz onayladıktan sonra sonraki bölüm açılır.</p>
        <div className="eg-eylem"><a className="btn" href={hrefs.home}>Eğitimim</a></div>
      </div>
    )
    : (
      <div className="eg-sonuc is-yanlis" role="status">
        <b>Testi geçemediniz.</b>
        <p className="eg-puan">{sonuc.puan} puan <span className="meta">(geçme notu {GECME_NOTU})</span></p>
        {sonuc.tekrar.length > 0
          ? (
            <>
              <p>Şu alt bölümleri yeniden okuyup soruları çözün, sonra testi tekrar deneyin:</p>
              <ul className="eg-tekrar">
                {sonuc.tekrar.map((t) => <li key={t.id}><a className="btn ghost" href={hrefs.ders(t.id)}>{t.baslik}</a></li>)}
              </ul>
            </>
          )
          : <p>Testi yeniden çözebilirsiniz.</p>}
        <div className="eg-eylem"><a className="btn ghost" href={hrefs.bolum(bolumId)}>Bölüme dön</a></div>
      </div>
    );
}

function TestAkisi({ atamaId, bolumId, onBasla, onSonuc, hrefs }) {
  const [faz, setFaz] = useState('basla'); // basla | soru | sonuc
  const [test, setTest] = useState(null); // { test_id, sorular }
  const [cevap, setCevap] = useState({}); // { soru_id: secenek_id }
  const [i, setI] = useState(0);
  const [busy, setBusy] = useState(false);
  const [sonuc, setSonuc] = useState(null);
  const [hata, setHata] = useState('');

  async function basla() {
    if (busy) return;
    setBusy(true); setHata('');
    try {
      const t = await testBaslat({ db: supabase, assignmentId: atamaId, sectionId: bolumId });
      const k = kayitOku(t.test_id);
      const gecerli = new Set(t.sorular.map((q) => q.id));
      const kayitli = k && k.cevap && typeof k.cevap === 'object' ? Object.fromEntries(Object.entries(k.cevap).filter(([q]) => gecerli.has(q))) : {};
      onBasla(); setTest(t); setCevap(kayitli); setI(k && Number.isInteger(k.i) && k.i >= 0 && k.i < t.sorular.length ? k.i : 0); setFaz('soru');
    } catch (e) { setHata(rpcHata(e)); } finally { setBusy(false); }
  }

  function sec(soruId, secenekId) {
    const yeni = { ...cevap, [soruId]: secenekId };
    setCevap(yeni);
    kayitYaz(test.test_id, { cevap: yeni, i });
  }
  function git(yeniI) { setI(yeniI); kayitYaz(test.test_id, { cevap, i: yeniI }); }

  async function gonder() {
    if (busy) return;
    const bos = test.sorular.filter((q) => !cevap[q.id]).length;
    if (bos > 0 && !(await ask({ title: `${bos} soru cevapsız`, body: 'Cevapsız sorular yanlış sayılır. Yine de göndermek istiyor musunuz?', confirm: 'Gönder', cancel: 'Sorulara dön' }))) return;
    setBusy(true); setHata('');
    try {
      const r = await testGonder({ db: supabase, testId: test.test_id, cevaplar: test.sorular.map((q) => ({ soru_id: q.id, secenek_id: cevap[q.id] || null })) });
      kayitSil(test.test_id);
      setSonuc(r); setFaz('sonuc'); onSonuc(r);
    } catch (e) { setHata(rpcHata(e)); } finally { setBusy(false); }
  }

  if (faz === 'basla') {
    return (
      <div className="eg-test-giris">
        <p>Bu bölümün sorularından rastgele seçilen sorular sorulur. Geçme notu {GECME_NOTU}.</p>
        <p>Cevapların doğrusu test sırasında ve sonunda gösterilmez. Kalırsanız yalnızca tekrar etmeniz gereken alt bölümler söylenir. İstediğiniz kadar deneyebilirsiniz.</p>
        <Msg>{hata}</Msg>
        <div className="eg-eylem"><button type="button" className="btn" disabled={busy} onClick={basla}>{busy ? 'Hazırlanıyor…' : 'Teste başla'}</button></div>
      </div>
    );
  }
  if (faz === 'sonuc') return <TestSonucu sonuc={sonuc} bolumId={bolumId} hrefs={hrefs} />;
  const soru = test.sorular[i];
  const son = i === test.sorular.length - 1;
  const cevaplanan = test.sorular.filter((q) => cevap[q.id]).length;
  return (
    <div className="eg-soru-kart">
      <p className="meta eg-ilerleme-metin">Soru {i + 1} / {test.sorular.length} · {cevaplanan} cevaplandı</p>
      <div className="eg-bar" role="progressbar" aria-valuemin={0} aria-valuemax={test.sorular.length} aria-valuenow={cevaplanan} aria-label="Test ilerlemesi"><i style={{ width: `${Math.round((cevaplanan / test.sorular.length) * 100)}%` }} /></div>
      <Secenekler key={soru.id} soru={soru} secim={cevap[soru.id] || ''} onSec={(o) => sec(soru.id, o)} bitti={false} />
      <Msg>{hata}</Msg>
      <div className="eg-eylem">
        <button type="button" className="btn ghost" disabled={busy || i === 0} onClick={() => git(i - 1)}>Geri</button>
        {son
          ? <button type="button" className="btn" disabled={busy} onClick={gonder}>{busy ? 'Gönderiliyor…' : 'Testi gönder'}</button>
          : <button type="button" className="btn" disabled={busy} onClick={() => git(i + 1)}>İleri</button>}
      </div>
    </div>
  );
}

export function EgitimTest({ c, id, ctx }) {
  const hrefs = ctx ? ctx.hrefs : egitimHref;
  const s = useLoad(async () => {
    const atamaId = ctx ? ctx.atamaId : (await atamamiGetir()).assignment_id;
    return { atamaId, sec: await altBolumler({ db: supabase, assignmentId: atamaId, sectionId: id }) };
  }, c.ver, [id, ctx ? ctx.atamaId : null], null);
  const d = s.data;
  const durum = d ? d.sec.test.durum : null;
  // Test başladıktan sonra akış, bölümün durumu değişse de (gönderince "kilitli" veya "geçti" olur) sonuç ekranını gösterecek şekilde açık kalır
  const [akis, setAkis] = useState(false);
  // Tekrar testi geçilince atama kapanır: üstteki geri bağlantısı kapanmış tekrar sayfasına değil Eğitimim'e gider
  const [tekrarBitti, setTekrarBitti] = useState(false);
  return (
    <>
      <GeriBaglantisi href={tekrarBitti ? hrefs.home : hrefs.bolum(id)}>{tekrarBitti ? 'Eğitimim' : 'Bölüme dön'}</GeriBaglantisi>
      <PageHead page="egitim" title={d ? `${d.sec.bolum.baslik}: bölüm testi` : 'Bölüm testi'} />
      <Loaded s={s}>
        {d && !akis && durum === 'kilitli' && <div className="notice is-warn" role="status">Önce bu bölümün tüm alt bölümlerini ve sorularını bitirin; test ondan sonra açılır. <a href={hrefs.bolum(id)}>Bölüme dön</a></div>}
        {d && !akis && durum === 'gecti' && <div className="eg-sonuc is-dogru" role="status"><b>Bu bölümün testini geçtiniz.</b><p>{ctx ? 'Tekrar tamamlandı.' : 'Mentor onayından sonra sonraki bölüm açılır.'}</p><div className="eg-eylem"><a className="btn" href={hrefs.home}>Eğitimim</a></div></div>}
        {d && (akis || durum === 'hazir' || durum === 'acik_deneme') && <TestAkisi key={id} atamaId={d.atamaId} bolumId={id} onBasla={() => setAkis(true)} onSonuc={(r) => setTekrarBitti(!!r.tekrar_bitti)} hrefs={hrefs} />}
      </Loaded>
    </>
  );
}
