'use client';
/* Eğitim: adres yönlendirmesi ve personel ekranları (Eğitimim, bölüm sayfası). Yönetici ve Manager içerik yazımını görür
   (Programlar, program ağacı, bölüm düzenleyicisi); ataması olan personel kendi bölümlerini, dersleri ve testleri.
   Rapor egitimrapor.js'tedir. Ders, soru ve test akışı egitimsoru.js'tedir. Asıl yetki veritabanındadır (RLS ve işlevler); bu ekran yalnızca ekranı korur. */
import { supabase } from '../lib/supabase';
import { altBolumler, benim, mentorListesi } from '../lib/egitim/api';
import { BOLUM_DURUMU, GECME_NOTU, bolumDurumu, kalanGunMetni, siradakiAdim } from '../lib/egitim/durum';
import { parseEgitimRoute, routeAllowed, egitimHref } from '../lib/egitim/route';
import { fmtD } from '../lib/util';
import { useHashRest } from './shell';
import { PageHead, useLoad, Loaded } from './data';
import { Empty } from './ui';
import { EgitimAdmin } from './egitimadmin';
import EgitimEdit from './egitimedit';
import { EgitimDers, EgitimTest } from './egitimsoru';
import { atamamiGetir, EgitimSekmeleri, GeriBaglantisi } from './egitimortak';
import { MentorEkrani } from './egitimmentor';
import { AtamaEkrani } from './egitimatama';
import { RaporEkrani } from './egitimrapor';

// Yönetici ve Manager'ın gördüğü görünümler; öteki adresler (bölüm, ders, test) onlar için ana sayfaya düşer
const YAZAR_ACIK = ['home', 'programlar', 'program', 'duzenle', 'atama', 'mentor', 'rapor'];

function MentorKarti({ b }) {
  return (
    <section className="eg-mentor card" aria-label="Mentor">
      {b.mentor
        ? <p>Mentorunuz: <b>{b.mentor.ad}</b>{b.yedek && <span className="meta"> · Yedek: {b.yedek.ad}</span>}</p>
        : <p>Henüz mentor atanmadı. Bölüm onaylarını yöneticiniz verir.</p>}
    </section>
  );
}

function Ilerleme({ yapilan, toplam }) {
  if (!toplam) return null;
  const yuzde = Math.round((yapilan / toplam) * 100);
  return (
    <>
      <p className="meta">{yapilan} / {toplam} alt bölüm</p>
      <div className="eg-bar" role="progressbar" aria-valuemin={0} aria-valuemax={100} aria-valuenow={yuzde} aria-label="Bölüm ilerlemesi"><i style={{ width: `${yuzde}%` }} /></div>
    </>
  );
}

function BolumKarti({ x }) {
  const d = bolumDurumu(x);
  const adim = siradakiAdim(x);
  const hazirlaniyor = x.durum === 'hazirlaniyor';
  let neden = '';
  if (d.anahtar === 'kilitli') neden = x.acilis ? `Bu bölüm ${fmtD(x.acilis)} tarihinde açılacak.` : 'Önceki bölümü bitirip mentor onayını alınca açılır.';
  if (hazirlaniyor) neden = 'Bu bölüm hazırlanıyor. Hazır olunca burada görünecek.';
  const sure = x.durum === 'devam' && x.due_on ? `Hedef: ${fmtD(x.due_on)} · ${kalanGunMetni(x.kalan_gun, x.geciken)}` : '';
  return (
    <li className={`eg-bolum eg-${d.anahtar}`}>
      <div className="eg-bolum-ust">
        <h2 className="eg-bolum-baslik">{hazirlaniyor ? 'Sıradaki bölüm' : x.baslik}</h2>
        <span className={`badge ${d.ton}`}>{d.etiket}</span>
      </div>
      {sure && <p className={x.geciken ? 'eg-gecikme' : 'meta'}>{sure}</p>}
      {(x.durum === 'devam' || x.durum === 'mentor_bekliyor' || x.durum === 'tamamlandi') && <Ilerleme yapilan={x.tamamlanan} toplam={x.alt_bolum_sayisi} />}
      {x.durum === 'mentor_bekliyor' && <p className="meta">Testi geçtiniz; mentor onayı bekleniyor.</p>}
      {neden && <p className="meta eg-neden">{neden}</p>}
      {adim.href && <a className={`btn${x.durum === 'tamamlandi' || x.durum === 'mentor_bekliyor' ? ' ghost' : ''}`} href={adim.href}>{adim.metin}</a>}
    </li>
  );
}

function EgitimHome({ c, sekmeler }) {
  const s = useLoad(() => benim({ db: supabase }), c.ver, [], null);
  const b = s.data;
  return (
    <>
      <PageHead page="egitim" title="Eğitimim" sub={b ? b.program : undefined} />
      {sekmeler}
      <Loaded s={s}>
        {b === null && <Empty title="Size atanmış bir eğitim yok.">Eğitim atandığında bölümleriniz burada görünür.</Empty>}
        {b && (
          <>
            <MentorKarti b={b} />
            {b.durum === 'tamamlandi' && <div className="notice" role="status">Eğitim programını tamamladınız. Derslere istediğiniz zaman dönebilirsiniz.</div>}
            {b.durum === 'iptal' && <div className="notice is-warn" role="status">Eğitim atamanız kapatıldı.</div>}
            {b.bolumler.length === 0
              ? <Empty title="Henüz açılmış bölüm yok." />
              : <ol className="eg-bolumler">{b.bolumler.map((x) => <BolumKarti key={x.id} x={x} />)}</ol>}
          </>
        )}
      </Loaded>
    </>
  );
}

function AltBolumSatiri({ a, tekrar }) {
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
      {a.durum === 'acik' && <a className="btn" href={egitimHref.ders(a.id)}>{a.dogru > 0 || tekrar ? 'Derse devam et' : 'Derse başla'}</a>}
      {a.durum === 'tamamlandi' && <a className="btn ghost" href={egitimHref.ders(a.id)}>Tekrar oku</a>}
      {a.durum === 'kilitli' && <p className="meta eg-neden">Önce önceki alt bölümü bitirin.</p>}
    </li>
  );
}

function TestSatiri({ sec, b, bolumId }) {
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
      {(t.durum === 'hazir' || t.durum === 'acik_deneme') && <a className="btn" href={egitimHref.test(bolumId)}>{t.durum === 'acik_deneme' ? 'Teste devam et' : 'Teste başla'}</a>}
      <p className="meta eg-onay-satiri">
        {durum === 'tamamlandi' ? 'Mentor onayladı.'
          : durum === 'mentor_bekliyor' ? `Mentor onayı bekleniyor${b.mentor ? ` (${b.mentor.ad})` : ''}.`
            : 'Testi geçince mentorunuz onaylar; sonraki bölüm onaydan sonra açılır.'}
      </p>
    </li>
  );
}

function EgitimBolum({ c, id }) {
  const s = useLoad(async () => {
    const b = await atamamiGetir();
    return { b, sec: await altBolumler({ db: supabase, assignmentId: b.assignment_id, sectionId: id }) };
  }, c.ver, [id], null);
  const d = s.data;
  const durum = d ? bolumDurumu({ durum: d.sec.bolum.durum }) : null;
  const tekrarIds = d ? new Set(d.sec.test.tekrar.map((x) => x.id)) : new Set();
  return (
    <>
      <GeriBaglantisi />
      <PageHead page="egitim" title={d ? d.sec.bolum.baslik : 'Bölüm'}>
        {durum && <span className={`badge ${BOLUM_DURUMU[durum.anahtar].ton}`}>{durum.etiket}</span>}
      </PageHead>
      <Loaded s={s}>
        {d && (
          <ol className="eg-bolumler">
            {d.sec.alt_bolumler.map((a) => <AltBolumSatiri key={a.id} a={a} tekrar={tekrarIds.has(a.id)} />)}
            <TestSatiri sec={d.sec} b={d.b} bolumId={id} />
          </ol>
        )}
      </Loaded>
    </>
  );
}

export default function EgitimScreen({ c }) {
  const rota = parseEgitimRoute(useHashRest());
  // Personelin mentoru olduğu kişiler var mı: Mentor sekmesi ve adresi için. Yönetici ve Manager için sorulmaz (hepsini görürler).
  const mentorYuku = useLoad(() => (c.isAdmin ? Promise.resolve([]) : mentorListesi({ db: supabase })), c.ver, [c.isAdmin], []);
  const mentorVar = Array.isArray(mentorYuku.data) && mentorYuku.data.length > 0;
  // Liste gelene kadar mentor adresi reddedilmez (ekran kısa süre boş görünmesin); gelince mentoru olmayan kişi için reddedilir
  if (!routeAllowed(rota, { isEditor: c.isAdmin, isMentor: mentorVar || mentorYuku.loading })) {
    return (
      <>
        <PageHead page="egitim" />
        <div className="notice is-warn" role="alert">Bu ekran için yetkiniz yok. <a href={egitimHref.home}>Eğitim'e dön</a></div>
      </>
    );
  }
  if (c.isAdmin) {
    const route = YAZAR_ACIK.includes(rota.view) ? rota : { view: 'home' };
    if (route.view === 'duzenle') return <EgitimEdit c={c} id={route.id} />;
    const sekmeler = (
      <EgitimSekmeleri aktif={['atama', 'mentor', 'rapor'].includes(route.view) ? route.view : 'home'}
        secenekler={[['home', 'Programlar'], ['atama', 'Atama'], ['mentor', 'Mentor'], ['rapor', 'Rapor']]} />
    );
    if (route.view === 'atama') return <AtamaEkrani c={c} sekmeler={sekmeler} />;
    if (route.view === 'mentor') return <MentorEkrani c={c} sekmeler={sekmeler} />;
    if (route.view === 'rapor') return <RaporEkrani c={c} sekmeler={sekmeler} />;
    return <EgitimAdmin programId={route.view === 'program' ? route.id : null} sekmeler={route.view === 'program' ? null : sekmeler} />;
  }
  const sekmeler = mentorVar
    ? <EgitimSekmeleri aktif={rota.view === 'mentor' || rota.view === 'rapor' ? rota.view : 'home'} secenekler={[['home', 'Eğitimim'], ['mentor', 'Mentor'], ['rapor', 'Rapor']]} />
    : null;
  if (rota.view === 'mentor') return <MentorEkrani c={c} sekmeler={sekmeler} />;
  if (rota.view === 'rapor') return <RaporEkrani c={c} sekmeler={sekmeler} />;
  if (rota.view === 'bolum') return <EgitimBolum c={c} id={rota.id} />;
  if (rota.view === 'ders') return <EgitimDers c={c} id={rota.id} />;
  if (rota.view === 'test') return <EgitimTest c={c} id={rota.id} />;
  return <EgitimHome c={c} sekmeler={sekmeler} />;
}
