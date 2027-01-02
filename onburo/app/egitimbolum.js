'use client';
/* Eğitim: bölüm sayfası (alt bölümler ve bölüm testi satırı). Hem program bölümü (#egitim/bolum/<id>) hem de tekrar (#egitim/tekrar/<atama>) için kullanılır.
   ctx verilmezse bugünkü davranış: atama atamamiGetir() ile bulunur, bağlantılar egitimHref'tendir. ctx = { atamaId, hrefs, not } verilirse (tekrar) atama ve
   bağlantılar oradan gelir; tekrar mentor onayı istemez, bu yüzden mentor metni yoktur. hrefs: { home, bolum(id), ders(id), test(id) } biçimindedir. */
import { supabase } from '../lib/supabase';
import { altBolumler } from '../lib/egitim/api';
import { BOLUM_DURUMU, GECME_NOTU, bolumDurumu } from '../lib/egitim/durum';
import { egitimHref } from '../lib/egitim/route';
import { PageHead, useLoad, Loaded } from './data';
import { atamamiGetir, GeriBaglantisi } from './egitimortak';

function AltBolumSatiri({ a, tekrar, hrefs }) {
  const durumEtiketi = { tamamlandi: ['Tamamlandı', 'is-ok'], acik: ['Sırada', 'is-info'], kilitli: ['Kilitli', ''] }[a.durum] || ['', ''];
  return (
    <li className={`eg-satir eg-${a.durum}`}>
      <div className="eg-satir-ust">
        <b className="eg-satir-baslik">{a.baslik}</b>
        <span className="eg-rozetler">
          {tekrar && <span className="badge is-late">Tekrar</span>}
          <span className={`badge ${durumEtiketi[1]}`}>{durumEtiketi[0]}</span>
        </span>
      </div>
      {a.soru > 0 && <p className="meta">{a.dogru} / {a.soru} soru doğru</p>}
      {a.durum === 'acik' && <a className="btn" href={hrefs.ders(a.id)}>{a.dogru > 0 || tekrar ? 'Derse devam et' : 'Derse başla'}</a>}
      {a.durum === 'tamamlandi' && <a className="btn ghost" href={hrefs.ders(a.id)}>Tekrar oku</a>}
      {a.durum === 'kilitli' && <p className="meta eg-neden">Önce önceki alt bölümü bitirin.</p>}
    </li>
  );
}

function TestSatiri({ sec, b, bolumId, hrefs, tekrarAtamasi }) {
  const t = sec.test;
  const durum = sec.bolum.durum;
  return (
    <li className="eg-satir eg-test">
      <div className="eg-satir-ust">
        <b className="eg-satir-baslik">Bölüm testi</b>
        <span className={`badge ${t.durum === 'gecti' ? 'is-ok' : ''}`}>{t.durum === 'gecti' ? 'Geçildi' : t.durum === 'kilitli' ? 'Kilitli' : 'Hazır'}</span>
      </div>
      {t.durum === 'kilitli' && <p className="meta eg-neden">Tüm alt bölümleri bitirince açılır.</p>}
      {t.son_puan !== null && t.son_puan !== undefined && <p className="meta">Son puan: {t.son_puan} (geçme notu {GECME_NOTU})</p>}
      {t.tekrar.length > 0 && <p className="eg-gecikme">Tekrar edilecek: {t.tekrar.map((x) => x.baslik).join(', ')}</p>}
      {(t.durum === 'hazir' || t.durum === 'acik_deneme') && <a className="btn" href={hrefs.test(bolumId)}>{t.durum === 'acik_deneme' ? 'Teste devam et' : 'Teste başla'}</a>}
      <p className="meta eg-onay-satiri">
        {tekrarAtamasi ? 'Testi geçince tekrar tamamlanır; mentor onayı gerekmez.'
          : durum === 'tamamlandi' ? 'Mentor onayladı.'
            : durum === 'mentor_bekliyor' ? `Mentor onayı bekleniyor${b.mentor ? ` (${b.mentor.ad})` : ''}.`
              : 'Testi geçince mentorunuz onaylar; sonraki bölüm onaydan sonra açılır.'}
      </p>
    </li>
  );
}

export function EgitimBolum({ c, id, ctx }) {
  const hrefs = ctx ? ctx.hrefs : egitimHref;
  const s = useLoad(async () => {
    if (ctx) return { b: null, sec: await altBolumler({ db: supabase, assignmentId: ctx.atamaId, sectionId: id }) };
    const b = await atamamiGetir();
    return { b, sec: await altBolumler({ db: supabase, assignmentId: b.assignment_id, sectionId: id }) };
  }, c.ver, [id, ctx ? ctx.atamaId : null], null);
  const d = s.data;
  const durum = d ? bolumDurumu({ durum: d.sec.bolum.durum }) : null;
  const tekrarIds = d ? new Set(d.sec.test.tekrar.map((x) => x.id)) : new Set();
  return (
    <>
      <GeriBaglantisi href={hrefs.home} />
      <PageHead page="egitim" title={d ? d.sec.bolum.baslik : 'Bölüm'}>
        {ctx ? <span className="badge is-info">Tekrar eğitimi</span> : durum && <span className={`badge ${BOLUM_DURUMU[durum.anahtar].ton}`}>{durum.etiket}</span>}
      </PageHead>
      {ctx && ctx.not && <p className="notice" role="status">Not: {ctx.not}</p>}
      <Loaded s={s}>
        {d && (
          <ol className="eg-bolumler">
            {d.sec.alt_bolumler.map((a) => <AltBolumSatiri key={a.id} a={a} tekrar={tekrarIds.has(a.id)} hrefs={hrefs} />)}
            <TestSatiri sec={d.sec} b={d.b} bolumId={id} hrefs={hrefs} tekrarAtamasi={!!ctx} />
          </ol>
        )}
      </Loaded>
    </>
  );
}
