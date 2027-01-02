'use client';
/* Eğitim: ilerleme raporu. Yönetici ve Manager tüm atamaları, mentor yalnızca kendi personelini görür (egitim_rapor bunu veritabanında sınırlar).
   Üstte durum kutuları ve pozisyon tablosu, altta kişi listesi. Kutuya tıklayınca liste süzülür. Durum ve gecikme veritabanında hesaplanır;
   puandan otomatik karar çıkmaz. Bu ekran yalnızca gösterir. Yönetici ve Manager ayrıca "Düzenli eğitim" (tekrar) raporuna geçebilir (mentor yalnızca
   onboarding raporunu görür; yeni adres yok, seçim bileşenin durumunda tutulur). */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { rapor } from '../lib/egitim/api';
import { egitimHref } from '../lib/egitim/route';
import { RAPOR_KUTULARI, raporSay, pozisyonSatirlari, raporSuz, raporSatiri } from '../lib/egitim/rapor';
import { todayStr } from '../lib/util';
import { PageHead, useLoad, Loaded } from './data';
import { Empty, Segmented } from './ui';
import { TekrarRaporu } from './egitimtekraryonet';

function Kutular({ sayilar, filtre, onSec }) {
  return (
    <div className="eg-kutular" role="group" aria-label="Duruma göre süz">
      {RAPOR_KUTULARI.map((k) => (
        <button key={k.anahtar} type="button" className={`eg-kutu${k.anahtar === 'geciken' ? ' is-late' : ''}`}
          aria-pressed={filtre === k.anahtar} onClick={() => onSec(k.anahtar)}>
          <b>{sayilar[k.anahtar]}</b><span>{k.etiket}</span>
        </button>
      ))}
    </div>
  );
}

function PozisyonTablosu({ satirlar }) {
  return (
    <table className="rtable eg-pozisyonlar">
      <caption className="sr">Pozisyona göre eğitim durumu</caption>
      <thead><tr><th>Pozisyon</th><th>Tamamlanan</th><th>Devam eden</th><th>Geciken</th><th>Onay bekleyen</th><th>Diğer</th></tr></thead>
      <tbody>{satirlar.map((p) => (
        <tr key={p.grup}>
          <td className="lead">{p.ad} <span className="meta">· {p.toplam} kişi</span></td>
          <td data-label="Tamamlanan">{p.tamamlandi}</td>
          <td data-label="Devam eden">{p.devam}</td>
          <td data-label="Geciken" className={p.geciken > 0 ? 'eg-gecikme' : undefined}>{p.geciken}</td>
          <td data-label="Onay bekleyen">{p.mentor_bekliyor}</td>
          <td data-label="Diğer" title="Başlamamış veya sıradaki bölümü hazırlanan">{p.diger}</td>
        </tr>))}
      </tbody>
    </table>
  );
}

function KisiSatiri({ x }) {
  return (
    <li className={`eg-satir eg-rapor-satir eg-${x.durum.anahtar}`}>
      <div className="eg-satir-ust">
        <b className="eg-satir-baslik">{x.ad}</b>
        <span className="eg-rozetler"><span className={`badge ${x.durum.ton}`}>{x.durum.etiket}</span></span>
      </div>
      <p className="meta">{x.grupAdi} · {x.programAdi}</p>
      {x.bolumMetni && <p>{x.bolumMetni}</p>}
      {x.hedefMetni && <p className={x.durum.anahtar === 'geciken' ? 'eg-gecikme' : 'meta'}>{x.hedefMetni}</p>}
      {x.puanMetni && <p className="meta">{x.puanMetni}</p>}
      {x.mentorMetni && <p className="meta">{x.mentorMetni}</p>}
      {x.uyari && <p className="eg-gecikme">{x.uyari}</p>}
      {x.durum.anahtar === 'mentor_bekliyor' && <a className="btn ghost" href={egitimHref.mentor}>Onay için Mentor sekmesine git</a>}
    </li>
  );
}

export function RaporEkrani({ c, sekmeler }) {
  const s = useLoad(() => rapor({ db: supabase }), c.ver, [], []);
  const [filtre, setFiltre] = useState(null);
  const [tur, setTur] = useState('onboarding'); // onboarding | tekrar (yalnızca yazarlar)
  const bugun = todayStr();
  const tum = Array.isArray(s.data) ? s.data : [];
  const sayilar = raporSay(tum);
  const liste = raporSuz(tum, filtre).map((x) => raporSatiri(x, bugun));
  const sec = (k) => setFiltre((f) => (f === k ? null : k));
  const etiket = filtre === 'diger' ? 'Başlamamış veya hazırlanan' : RAPOR_KUTULARI.find((k) => k.anahtar === filtre)?.etiket;
  return (
    <>
      <PageHead page="egitim" title="Rapor" sub={c.isAdmin ? (tur === 'tekrar' ? 'Düzenli eğitim' : `${sayilar.toplam} kişi`) : 'Mentoru olduğunuz personel'} />
      {sekmeler}
      {c.isAdmin && (
        <div className="tabs">
          <Segmented label="Rapor türü" value={tur} onChange={setTur} options={[['onboarding', 'Onboarding'], ['tekrar', 'Düzenli eğitim']]} />
        </div>
      )}
      {c.isAdmin && tur === 'tekrar' && <TekrarRaporu c={c} />}
      {!(c.isAdmin && tur === 'tekrar') && <Loaded s={s}>
        {tum.length === 0
          ? <Empty title="Raporda gösterilecek kişi yok">{c.isAdmin ? 'Atama sekmesinden eğitim atandığında kişiler burada görünür.' : 'Mentoru olduğunuz bir personelin eğitimi başladığında burada görünür.'}</Empty>
          : (
            <>
              <Kutular sayilar={sayilar} filtre={filtre} onSec={sec} />
              {sayilar.diger > 0 && (
                <p className="meta eg-diger">
                  <button type="button" className="btn ghost sm" aria-pressed={filtre === 'diger'} onClick={() => sec('diger')}>
                    Başlamamış veya sıradaki bölümü hazırlanan: {sayilar.diger}
                  </button>
                </p>
              )}
              <h2 className="eg-h">Pozisyonlara göre</h2>
              <PozisyonTablosu satirlar={pozisyonSatirlari(tum)} />
              <h2 className="eg-h">Kişiler{etiket ? ` · ${etiket}` : ''} <span className="meta">({liste.length})</span></h2>
              {filtre && <p><button type="button" className="btn ghost sm" onClick={() => setFiltre(null)}>Süzmeyi kaldır</button></p>}
              {liste.length === 0
                ? <Empty title="Bu durumda kimse yok" />
                : <ul className="eg-bolumler eg-rapor-liste">{liste.map((x) => <KisiSatiri key={x.id} x={x} />)}</ul>}
            </>
          )}
      </Loaded>}
    </>
  );
}
