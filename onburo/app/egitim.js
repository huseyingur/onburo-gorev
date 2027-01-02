'use client';
/* Eğitim: adres yönlendirmesi ve personel ekranları (Eğitimim; bölüm sayfası egitimbolum.js'te, tekrar eğitimleri egitimtekrar.js'tedir). Yönetici ve Manager içerik yazımını görür
   (Programlar, program ağacı, bölüm düzenleyicisi); ataması olan personel kendi bölümlerini, dersleri ve testleri.
   Rapor egitimrapor.js'tedir. Ders, soru ve test akışı egitimsoru.js'tedir. Asıl yetki veritabanındadır (RLS ve işlevler); bu ekran yalnızca ekranı korur. */
import { supabase } from '../lib/supabase';
import { benim, mentorListesi, tekrarlarim } from '../lib/egitim/api';
import { bolumDurumu, kalanGunMetni, siradakiAdim } from '../lib/egitim/durum';
import { parseEgitimRoute, routeAllowed, egitimHref } from '../lib/egitim/route';
import { fmtD } from '../lib/util';
import { useHashRest } from './shell';
import { PageHead, useLoad, Loaded } from './data';
import { Empty } from './ui';
import { EgitimAdmin } from './egitimadmin';
import EgitimEdit from './egitimedit';
import { EgitimDers, EgitimTest } from './egitimsoru';
import { EgitimBolum } from './egitimbolum';
import { TekrarBolum, TekrarDers, TekrarKarti, TekrarTest } from './egitimtekrar';
import { EgitimSekmeleri } from './egitimortak';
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
  // Tekrar listesi sorulamazsa (ör. v88 henüz uygulanmadı) program ekranı etkilenmez: boş liste sayılır
  const s = useLoad(async () => {
    const [b, t] = await Promise.all([benim({ db: supabase }), tekrarlarim({ db: supabase }).catch(() => [])]);
    return { b, t: Array.isArray(t) ? t : [] };
  }, c.ver, [], { b: null, t: [] });
  const { b, t } = s.data;
  return (
    <>
      <PageHead page="egitim" title="Eğitimim" sub={b ? b.program : undefined} />
      {sekmeler}
      <Loaded s={s}>
        {t.length > 0 && <TekrarKarti items={t} />}
        {b === null && t.length === 0 && <Empty title="Size atanmış bir eğitim yok.">Eğitim atandığında bölümleriniz burada görünür.</Empty>}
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
  if (rota.view === 'tekrar') return <TekrarBolum c={c} id={rota.id} />;
  if (rota.view === 'tekrarders') return <TekrarDers c={c} id={rota.id} altId={rota.altId} />;
  if (rota.view === 'tekrartest') return <TekrarTest c={c} id={rota.id} />;
  return <EgitimHome c={c} sekmeler={sekmeler} />;
}
