'use client';
/* Menüde "Eğitim" görünsün mü: ataması olan, mentorluk yapan ya da tekrar eğitimi olan personel için bir kez (ve Eğitim sayfası açıkken yenilemede) sorulur.
   Tekrar listesi sorulamazsa (ör. v90 henüz uygulanmadı) boş sayılır; menü eski kurala döner.
   true / false; null = henüz bilinmiyor ya da sorulamadı (sayfa açılabilir, menüde görünmez). Yönetici / Manager için sorulmaz.
   Asıl yetki veritabanındadır; bu yalnızca menüyü belirler. */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { benim, mentorListesi, tekrarlarim } from '../lib/egitim/api';
import { menuGorunur } from '../lib/egitim/durum';

export function useEgitimVar({ meId, skip, ver }) {
  const [v, setV] = useState(null);
  useEffect(() => {
    if (!meId || skip) { setV(null); return undefined; } // eslint-disable-line react-hooks/set-state-in-effect -- oturum yok / atlandı: menü durumu sıfırlanır
    let live = true;
    Promise.all([benim({ db: supabase }), mentorListesi({ db: supabase }), tekrarlarim({ db: supabase }).catch(() => [])])
      .then(([b, m, t]) => { if (live) setV(menuGorunur({ benim: b, mentorListesi: m, tekrarlar: t })); })
      .catch(() => { if (live) setV(null); });
    return () => { live = false; };
  }, [meId, skip, ver]);
  return v;
}
