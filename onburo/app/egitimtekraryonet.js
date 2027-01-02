'use client';
/* Eğitim 4. aşama (düzenli eğitim), yönetici tarafı: bölüm düzenleyicideki "Düzenli tekrar" kartı ve "Düzenli eğitim" raporu (Yönetici ve Manager).
   Tekrar aralığı ve "tekrar okunmalı" işareti taslak ve yayın akışından BAĞIMSIZdır: kendi işlevleriyle anında kaydedilir (egitim_tekrar_ayarla,
   egitim_tekrar_isaretle). Kaydetmeden önce kaç kişiyi etkilediği gösterilir ve onay istenir. Durum, vade ve sayılar veritabanında hesaplanır;
   bu ekran yalnızca gösterir. Asıl yetki veritabanındadır (işlevler ve RLS). */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { rpcHata, tekrarAyarla, tekrarIsaretiIptal, tekrarIsaretle, tekrarOnizle, tekrarRaporu } from '../lib/egitim/api';
import { EGITIM_GRUPLARI } from '../lib/egitim/taslak';
import { aralikGecerli, isaretOnayMetni, isaretSatiri, onizlemeMetni, raporKisiSatiri } from '../lib/egitim/tekrar';
import { Loaded, useLoad } from './data';
import { Empty, Field, Msg, ask } from './ui';

const NOT_EN_COK = 300;

async function gecmisYukle(bolumId) {
  const { data, error } = await supabase.from('egitim_tekrar_isaretleri')
    .select('id, section_id, marked_at, marked_by, note, due_on, cancelled_at, cancelled_by')
    .eq('section_id', bolumId).order('marked_at', { ascending: false });
  if (error) throw error;
  return Array.isArray(data) ? data : [];
}

function Gecmis({ bolumId, people, yenile, onIptal }) {
  const s = useLoad(() => gecmisYukle(bolumId), yenile, [bolumId], []);
  const adlar = Object.fromEntries((people || []).map((p) => [p.id, p.full_name]));
  return (
    <>
      <h3 className="eg-h">"Tekrar okunmalı" geçmişi</h3>
      <Loaded s={s}>
        {s.data.length === 0
          ? <p className="wk-yok">Bu bölüm için henüz işaret yok.</p>
          : (
            <ul className="eg-bolumler eg-isaretler">
              {s.data.map((r) => {
                const x = isaretSatiri(r, adlar);
                return (
                  <li key={r.id} className="eg-satir">
                    <div className="eg-satir-ust">
                      <b className="eg-satir-baslik">{x.tarih} · {x.kim}</b>
                      <span className={`badge ${x.durum === 'Etkin' ? 'is-info' : ''}`}>{x.durum}</span>
                    </div>
                    <p>{x.not}</p>
                    {x.durum === 'Etkin' && <button type="button" className="btn ghost sm" onClick={() => onIptal(r.id)}>Geri al</button>}
                  </li>
                );
              })}
            </ul>
          )}
      </Loaded>
    </>
  );
}

// bolumId: bölüm; aralikAy: kayıtlı tekrar aralığı (null = yok); yayinda: bölüm yayında mı; onDegisti(ay): aralık kaydedilince; people: c.people (kişi adları için)
export function DuzenliTekrarKarti({ bolumId, aralikAy, yayinda, onDegisti, people }) {
  const [deger, setDeger] = useState(aralikAy === null || aralikAy === undefined ? '' : String(aralikAy));
  const [hata, setHata] = useState('');
  const [mesaj, setMesaj] = useState('');
  const [onizle, setOnizle] = useState(null); // { ay, metin } — "Kaydetmeden önce" paneli
  const [busy, setBusy] = useState(false);
  const [notAcik, setNotAcik] = useState(false);
  const [isaretNot, setIsaretNot] = useState('');
  const [onay, setOnay] = useState(null); // { sayi, metin } — işaret onayı
  const [yenile, setYenile] = useState(0);

  function degisti(v) { setDeger(v); setHata(''); setMesaj(''); setOnizle(null); }

  async function kaydet() {
    if (busy) return;
    setHata(''); setMesaj('');
    const g = aralikGecerli(deger);
    if (!g.ok) { setHata(g.hata); return; }
    setBusy(true);
    try {
      const o = await tekrarOnizle({ db: supabase, sectionId: bolumId, ay: g.ay });
      setOnizle({ ay: g.ay, metin: onizlemeMetni(o) });
    } catch (e) { setHata(rpcHata(e)); } finally { setBusy(false); }
  }
  async function onayla() {
    if (busy || !onizle) return;
    setBusy(true); setHata('');
    try {
      await tekrarAyarla({ db: supabase, sectionId: bolumId, ay: onizle.ay });
      setMesaj('Tekrar aralığı kaydedildi.');
      const ay = onizle.ay;
      setOnizle(null);
      onDegisti(ay);
    } catch (e) { setHata(rpcHata(e)); } finally { setBusy(false); }
  }

  const notTemiz = isaretNot.trim();
  async function isaretle() {
    if (busy || !notTemiz) return;
    setBusy(true); setHata(''); setMesaj('');
    try {
      const o = await tekrarOnizle({ db: supabase, sectionId: bolumId, ay: aralikAy === undefined ? null : aralikAy });
      const sayi = o && Number.isInteger(o.bitiren) ? o.bitiren : 0;
      setOnay({ sayi, metin: isaretOnayMetni(sayi) });
    } catch (e) { setHata(rpcHata(e)); } finally { setBusy(false); }
  }
  async function isaretOnayla() {
    if (busy || !onay) return;
    setBusy(true); setHata('');
    try {
      const n = await tekrarIsaretle({ db: supabase, sectionId: bolumId, not: notTemiz });
      setMesaj(`${n} kişiye atandı.`);
      setOnay(null); setNotAcik(false); setIsaretNot('');
      setYenile((k) => k + 1);
    } catch (e) { setHata(rpcHata(e)); } finally { setBusy(false); }
  }
  async function geriAl(isaretId) {
    if (busy) return;
    if (!(await ask({ title: 'İşaret geri alınsın mı?', body: 'Bu işareti geri almak istiyor musunuz? Başlamış tekrarlar yerinde kalır.', confirm: 'Geri al', cancel: 'Vazgeç' }))) return;
    setBusy(true); setHata(''); setMesaj('');
    try {
      await tekrarIsaretiIptal({ db: supabase, markId: isaretId });
      setMesaj('İşaret geri alındı.');
      setYenile((k) => k + 1);
    } catch (e) { setHata(rpcHata(e)); } finally { setBusy(false); }
  }

  return (
    <section className="eg-tekrar-yonet" aria-labelledby="eg-dt-baslik">
      <h2 id="eg-dt-baslik" className="eg-h">Düzenli tekrar</h2>
      <p className="hint">Bu bölümü bitiren personelin belli aralıkla yeniden yapması için. Taslak ve Yayınla düğmelerinden bağımsızdır: buradaki değişiklik hemen kaydedilir.</p>
      <Msg>{hata}</Msg>
      <Msg ok>{mesaj}</Msg>
      <Field label="Tekrar aralığı (ay)" hint="Boş bırakırsanız bu bölüm tekrar edilmez." optional>
        <input type="number" inputMode="numeric" min={1} max={60} value={deger} onChange={(e) => degisti(e.target.value)} />
      </Field>
      {onizle
        ? (
          <div className="notice" role="group" aria-label="Kaydetmeden önce">
            <b>Kaydetmeden önce</b>
            <p>{onizle.ay === null ? 'Tekrar aralığı kaldırılacak. ' : `Aralık ${onizle.ay} ay olacak. `}{onizle.metin}</p>
            <div className="eg-eylem">
              <button type="button" className="btn" disabled={busy} onClick={onayla}>Onayla ve kaydet</button>
              <button type="button" className="btn ghost" disabled={busy} onClick={() => setOnizle(null)}>Vazgeç</button>
            </div>
          </div>
        )
        : <div className="eg-eylem"><button type="button" className="btn" disabled={busy} onClick={kaydet}>Kaydet</button></div>}

      <h3 className="eg-h">Tekrar okunmalı</h3>
      <p className="hint">Bir prosedür önemli ölçüde değiştiyse, bölümü daha önce bitiren herkese yeniden atanır. Not personele görünür.</p>
      {!yayinda && <p className="meta">Bölüm yayında değil.</p>}
      {!notAcik
        ? <div className="eg-eylem"><button type="button" className="btn ghost" disabled={!yayinda || busy} onClick={() => setNotAcik(true)}>Tekrar okunmalı</button></div>
        : (
          <div className="eg-isaret-form">
            <Field label="Not (personele gösterilir)" required>
              <textarea rows={3} maxLength={NOT_EN_COK} value={isaretNot} onChange={(e) => { setIsaretNot(e.target.value); setOnay(null); }} />
            </Field>
            <p className="meta" aria-live="polite">{isaretNot.length} / {NOT_EN_COK}</p>
            {onay
              ? (
                <div className="notice" role="group" aria-label="İşaret onayı">
                  <p>{onay.metin}</p>
                  <div className="eg-eylem">
                    <button type="button" className="btn" disabled={busy || onay.sayi === 0} onClick={isaretOnayla}>Onayla</button>
                    <button type="button" className="btn ghost" disabled={busy} onClick={() => setOnay(null)}>Vazgeç</button>
                  </div>
                </div>
              )
              : (
                <div className="eg-eylem">
                  <button type="button" className="btn" disabled={busy || !notTemiz} onClick={isaretle}>İşaretle</button>
                  <button type="button" className="btn ghost" disabled={busy} onClick={() => { setNotAcik(false); setIsaretNot(''); }}>Vazgeç</button>
                </div>
              )}
          </div>
        )}
      <Gecmis bolumId={bolumId} people={people} yenile={yenile} onIptal={geriAl} />
    </section>
  );
}

/* ---------- Düzenli eğitim raporu ---------- */

const grupAdi = (k) => (EGITIM_GRUPLARI.find((g) => g.key === k) || {}).label || k || '';

function BolumKarti({ b }) {
  const say = b.sayilar || {};
  const kisiler = Array.isArray(b.kisiler) ? b.kisiler : [];
  const etiketler = [['Güncel', say.guncel, 'is-ok'], ['Yaklaşan', say.yaklasan, 'is-new'], ['Dolan', say.dolan, 'is-late'], ['Okunmalı', say.okunmali, 'is-info'], ['Devam', say.devam, '']];
  return (
    <li className="eg-bolum">
      <div className="eg-bolum-ust">
        <h3 className="eg-bolum-baslik">{b.bolum_adi}</h3>
        <span className="meta">{grupAdi(b.program_grubu)}</span>
      </div>
      <p className="meta">{b.aralik_ay ? `Aralık: ${b.aralik_ay} ay` : 'Aralık yok'} · Bölümü bitiren: {say.bitiren ?? 0}</p>
      <div className="eg-rozetler" role="group" aria-label="Durum sayıları">
        {etiketler.map(([ad, n, ton]) => <span key={ad} className={`badge ${ton}`}>{ad} {n ?? 0}</span>)}
      </div>
      {kisiler.length > 0 && (
        <ul className="eg-tekrar-kisiler">
          {kisiler.map((k) => {
            const x = raporKisiSatiri(k);
            return (
              <li key={k.profile_id}>
                <b>{x.ad}</b>
                <span className={`badge ${x.durum.ton}`}>{x.durum.etiket}</span>
                {x.vade && <span className={k.kalan < 0 ? 'eg-gecikme' : 'meta'}>{x.vade}</span>}
                {x.devam && <span className="badge is-info">Başladı</span>}
              </li>
            );
          })}
        </ul>
      )}
    </li>
  );
}

export function TekrarRaporu({ c }) {
  const s = useLoad(() => tekrarRaporu({ db: supabase }), c.ver, [], []);
  const liste = Array.isArray(s.data) ? s.data : [];
  return (
    <Loaded s={s}>
      {liste.length === 0
        ? <Empty title="Henüz düzenli tekrarı olan bölüm yok.">Bir bölümün düzenleyicisinden tekrar aralığı girildiğinde burada görünür.</Empty>
        : <ul className="eg-bolumler eg-tekrar-rapor">{liste.map((b) => <BolumKarti key={b.section_id} b={b} />)}</ul>}
    </Loaded>
  );
}
