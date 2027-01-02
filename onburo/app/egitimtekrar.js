'use client';
/* Eğitim 4. aşama (düzenli eğitim): personelin "Tekrar eğitimleri" kartı ve tekrar ekranları. Tekrar, bir bölümün baştan yapılmasıdır
   (dersler, sorular, bölüm testi; geçme notu 80); mentor onayı yoktur, test geçilince kapanır. Durum, vade ve "tekrar okunmalı" veritabanında
   türetilir (egitim_tekrarlarim); Başla egitim_tekrar_basla çağırır. Ekranlar program ekranlarının aynısıdır: egitimbolum.js ve egitimsoru.js
   isteğe bağlı ctx = { atamaId, hrefs, not } alır. Asıl yetki veritabanındadır; bu ekran yalnızca gösterir. */
import { useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { rpcHata, tekrarBasla, tekrarlarim } from '../lib/egitim/api';
import { egitimHref } from '../lib/egitim/route';
import { tekrarSatiri } from '../lib/egitim/tekrar';
import { PageHead, useLoad, Loaded } from './data';
import { Msg } from './ui';
import { EgitimBolum } from './egitimbolum';
import { EgitimDers, EgitimTest } from './egitimsoru';
import { GeriBaglantisi } from './egitimortak';

const git = (adres) => { window.location.hash = adres; };

// Eğitimim sayfasındaki kart. items: egitim_tekrarlarim() satırları (yaklaşan, dolan, "tekrar okunmalı" ya da başlamış tekrarlar).
export function TekrarKarti({ items }) {
  const [busy, setBusy] = useState(false);
  const [hata, setHata] = useState('');
  const kilit = useRef(false); // çift tıklama: state güncellenmeden gelen ikinci tıklamayı da durdurur
  async function basla(sectionId) {
    if (kilit.current) return;
    kilit.current = true; setBusy(true); setHata('');
    try {
      const atama = await tekrarBasla({ db: supabase, sectionId });
      git(egitimHref.tekrar(atama));
    } catch (e) { setHata(rpcHata(e)); } finally { kilit.current = false; setBusy(false); }
  }
  return (
    <section className="eg-tekrar-kart" aria-labelledby="eg-tekrar-baslik">
      <h2 id="eg-tekrar-baslik" className="eg-h">Tekrar eğitimleri</h2>
      <Msg>{hata}</Msg>
      <ul className="eg-bolumler">
        {items.map((oge) => {
          const s = tekrarSatiri(oge);
          return (
            <li key={oge.section_id} className="eg-bolum">
              <div className="eg-bolum-ust">
                <h3 className="eg-bolum-baslik">{s.baslik}</h3>
                <span className={`badge ${s.durum.ton}`}>{s.durum.etiket}</span>
              </div>
              {s.vade && <p className={oge.kalan < 0 ? 'eg-gecikme' : 'meta'}>{s.vade}</p>}
              {s.not && <p className="meta eg-neden">Not: {s.not}</p>}
              {s.dugme.href
                ? <a className="btn" href={s.dugme.href}>{s.dugme.metin}</a>
                : <button type="button" className="btn" disabled={busy} onClick={() => basla(oge.section_id)}>{s.dugme.metin}</button>}
            </li>
          );
        })}
      </ul>
    </section>
  );
}

// Tekrar ataması kimliğinden bölümü bulur (egitim_tekrarlarim açık tekrarı listeler). Bulunamazsa ya da tamamlanmışsa kısa bir ileti ve Eğitimim bağlantısı.
function useTekrar(c, id) {
  return useLoad(async () => {
    const liste = await tekrarlarim({ db: supabase });
    return (Array.isArray(liste) ? liste : []).find((x) => x.assignment_id === id) || null;
  }, c.ver, [id], null);
}

function Bulunamadi() {
  return (
    <>
      <GeriBaglantisi />
      <PageHead page="egitim" title="Tekrar eğitimi" />
      <div className="notice is-warn" role="status">Bu tekrar bulunamadı veya tamamlandı. <a href={egitimHref.home}>Eğitimim</a></div>
    </>
  );
}

function ctxKur(id, oge) {
  return {
    atamaId: id,
    not: oge.durum === 'okunmali' && typeof oge.isaret_notu === 'string' ? oge.isaret_notu : '',
    hrefs: {
      home: egitimHref.home,
      bolum: () => egitimHref.tekrar(id),
      ders: (alt) => egitimHref.tekrarDers(id, alt),
      test: () => egitimHref.tekrarTest(id),
    },
  };
}

export function TekrarBolum({ c, id }) {
  const s = useTekrar(c, id);
  return (
    <Loaded s={s}>
      {s.data ? <EgitimBolum c={c} id={s.data.section_id} ctx={ctxKur(id, s.data)} /> : <Bulunamadi />}
    </Loaded>
  );
}

export function TekrarDers({ c, id, altId }) {
  const s = useTekrar(c, id);
  return (
    <Loaded s={s}>
      {s.data ? <EgitimDers c={c} id={altId} ctx={ctxKur(id, s.data)} /> : <Bulunamadi />}
    </Loaded>
  );
}

export function TekrarTest({ c, id }) {
  const s = useTekrar(c, id);
  return (
    <Loaded s={s}>
      {s.data ? <EgitimTest c={c} id={s.data.section_id} ctx={ctxKur(id, s.data)} /> : <Bulunamadi />}
    </Loaded>
  );
}
