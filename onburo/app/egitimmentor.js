'use client';
/* Eğitim: mentor ekranı. Mentor (ve yedek mentor) kendi personelini, Yönetici ve Manager tüm açık atamaları görür.
   Testi geçmiş bölümde tek "Tamam" düğmesi vardır; başka düğme veya not alanı yoktur. Asıl yetki veritabanındadır
   (egitim_mentor_listesi ve egitim_mentor_tamam); bu ekran yalnızca gösterir ve çağırır. */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { mentorListesi, mentorTamam, rpcHata } from '../lib/egitim/api';
import { mentorSatiri, mentorSonucMetni } from '../lib/egitim/atama';
import { todayStr } from '../lib/util';
import { PageHead, useLoad, Loaded } from './data';
import { Empty, ask, toast } from './ui';

function MentorKarti({ x, busy, onTamam }) {
  return (
    <li className={`eg-satir eg-mentor-satir${x.tamamVar ? ' eg-bekliyor' : ''}`}>
      <div className="eg-satir-ust">
        <b className="eg-satir-baslik">{x.ad}</b>
        <span className="eg-rozetler"><span className={`badge ${x.durum.ton}`}>{x.durum.etiket}</span></span>
      </div>
      <p className="meta">{x.grupAdi}{x.bolumBaslik ? ` · ${x.bolumBaslik}` : ''}</p>
      {x.puanMetni && <p className="meta">{x.puanMetni}</p>}
      {x.hedefMetni && <p className={x.durum.anahtar === 'geciken' ? 'eg-gecikme' : 'meta'}>{x.hedefMetni}</p>}
      {x.uyari && <p className="meta">{x.uyari}</p>}
      {x.tamamVar && <button type="button" className="btn" disabled={busy} onClick={() => onTamam(x)}>Tamam</button>}
    </li>
  );
}

export function MentorEkrani({ c, sekmeler }) {
  const [sayac, setSayac] = useState(0);
  const [busy, setBusy] = useState(false);
  const s = useLoad(() => mentorListesi({ db: supabase }), c.ver + sayac, [], []);
  const bugun = todayStr();
  const satirlar = (Array.isArray(s.data) ? s.data : []).map((x) => mentorSatiri(x, bugun));
  const bekleyen = satirlar.filter((x) => x.tamamVar).length;

  async function tamam(x) {
    if (busy) return;
    setBusy(true);
    try {
      const onay = await ask({
        title: `${x.ad} için bölüm onaylansın mı?`,
        body: `"${x.bolumBaslik}" bölümünün testini geçti. Onaydan sonra sonraki bölüm açılır; geri alınamaz.`,
        confirm: 'Tamam',
      });
      if (!onay) return;
      const r = await mentorTamam({ db: supabase, assignmentId: x.id, sectionId: x.bolumId });
      toast(`${x.ad}: ${mentorSonucMetni(r)}`);
    } catch (e) {
      toast(rpcHata(e), { error: true });
    } finally {
      setBusy(false);
      setSayac((n) => n + 1);
    }
  }

  return (
    <>
      <PageHead page="egitim" title="Mentor" sub={bekleyen ? `${bekleyen} kişi onayınızı bekliyor` : 'Personelinizin eğitim durumu'} />
      {sekmeler}
      <Loaded s={s}>
        {satirlar.length === 0
          ? <Empty title="Listelenecek personel yok">Mentoru olduğunuz bir personelin eğitimi başladığında burada görünür.</Empty>
          : <ul className="eg-bolumler">{satirlar.map((x) => <MentorKarti key={x.id} x={x} busy={busy} onTamam={tamam} />)}</ul>}
      </Loaded>
    </>
  );
}
