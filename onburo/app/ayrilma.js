'use client';
import { useEffect, useLayoutEffect, useRef } from 'react';
import { guardLeave } from '../lib/navguard';
import { ask } from './ui';

/* Yazılmış ama kaydedilmemiş bilgi varken sekme / departman / sayfa değiştirme ve yenileme sorulur.
   vazgec: "ayrıl" denince yazılanları siler (aynı ekran açık kalırsa da koruma yeniden kurulabilsin) */
export function useAyrilmaKorumasi(kirli, vazgec) {
  const son = useRef(vazgec);
  useLayoutEffect(() => { son.current = vazgec; });
  useEffect(() => {
    if (!kirli) return;
    return guardLeave(window, () => true, async () => {
      const ayril = await ask({ title: 'Kaydedilmemiş bilgi var', body: 'Ayrılırsanız yazdıklarınız silinir.', confirm: 'Kaydetmeden ayrıl', cancel: 'Düzenlemeye dön', danger: true });
      if (ayril) son.current();
      return ayril;
    });
  }, [kirli]);
}
