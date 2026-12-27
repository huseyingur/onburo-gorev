'use client';
import { useEffect } from 'react';
import { logError } from './errlog';

/* Beklenmeyen ekran hatasında boş sayfa yerine Türkçe açıklama ve yeniden deneme */
export default function Error({ error, reset }) {
  useEffect(() => { logError(error); }, [error]);
  return (
    <main className="centered">
      <div className="narrow state is-error" role="alert">
        <b>Bir sorun oluştu</b>
        <p>Sayfa gösterilemedi. Tekrar deneyin; sorun sürerse sayfayı yenileyin.</p>
        <button type="button" className="btn" onClick={() => reset()}>Tekrar dene</button>
      </div>
    </main>
  );
}
