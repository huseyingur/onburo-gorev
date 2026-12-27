'use client';
/* Menüde "Eğitim" görünsün mü: ataması olan veya mentorluk yapan personel için bir kez (ve Eğitim sayfası açıkken yenilemede) sorulur.
   true / false; null = henüz bilinmiyor ya da sorulamadı (sayfa açılabilir, menüde görünmez). Yönetici / Manager için sorulmaz.
   Asıl yetki veritabanındadır; bu yalnızca menüyü belirler. */
import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';
import { benim, mentorListesi } from '../lib/egitim/api';
import { menuGorunur } from '../lib/egitim/durum';

export function useEgitimVar({ meId, skip, ver }) {
  const [v, setV] = useState(null);
  useEffect(() => {
    if (!meId || skip) { setV(null); return undefined; } // eslint-disable-line react-hooks/set-state-in-effect -- oturum yok / atlandı: menü durumu sıfırlanır
    let live = true;
    Promise.all([benim({ db: supabase }), mentorListesi({ db: supabase })])
      .then(([b, m]) => { if (live) setV(menuGorunur({ benim: b, mentorListesi: m })); })
      .catch(() => { if (live) setV(null); });
    return () => { live = false; };
  }, [meId, skip, ver]);
  return v;
}
