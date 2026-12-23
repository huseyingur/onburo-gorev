'use client';
/* Beklenmeyen ekran hatasında boş sayfa yerine Türkçe açıklama ve yeniden deneme */
export default function Error({ reset }) {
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
