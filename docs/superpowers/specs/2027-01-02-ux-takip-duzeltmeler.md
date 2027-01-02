# UX takip düzeltmeleri — tasarım notu

Kaynak: 2027-01-02 tarihli UX/UI denetimi (taban `20ae8af`). Önceki denetim `PROJECT.md`'ye
(Aralık başı anlık görüntüsü) dayanıyordu; bu notta gerçek `main` kodu okunarak doğrulandı.

## Doğrulama sonucu: önceki 6 bulgudan 4'ü zaten çözülmüş

Repo, `docs/superpowers/plans/2026-12-23-duzeltme-plani.md` ve kök `PLAN.md` ile daha önce
kapsamlı bir arayüz denetiminden geçmiş ve çoğu madde uygulanmış. Doğrulanan durum:

| Önceki bulgu | Durum | Kanıt |
|---|---|---|
| Kalıcı silme onayı belirsiz | **Çözülmüş** | `taskform.js:169` zaten `ask({danger:true, body:'Silinen görev raporlardan da çıkar. Yalnızca yapılmayacaksa "Görevi iptal et" kullanın.'})` kullanıyor |
| İçe aktarmada hata/eşleşme geri bildirimi yok | **Çözülmüş** | `setup.js` isim eşleştirme önerisi sunuyor; `shiftgen.js` önizlemede `{n} uyarı` listesi gösteriyor |
| "Görev şablonları" / "Tekrarlayan" isim karmaşası | **Çözülmüş** | `manage.js` artık "Hızlı şablondan başla" / "Tekrarlayan görev" olarak ayrı ve net |
| PIN kilidinde sonraki adım yok | **Kısmen çözülmüş** | `api/login/route.js` "15 dakika sonra tekrar deneyin" mesajı veriyor; PIN'i gerçekten unutan biri için yönlendirme hâlâ yok |
| Yetki tutarsızlığı (`has_perm`/`canFor`) | Tek `canFor` fonksiyonunda birleşmiş; kayıt yoksa varsayılan hâlâ gözden geçirilebilir ama bu **plan kapsamı dışı** (SQL/RLS tarafı doğrulanmadı) |
| Personel raporu eksik/dışa aktarılamıyor | **Hâlâ açık** | `report.js` alt madde uyarısını zaten gösteriyor (`sub="...alt maddeler dahil değildir"`) ama CSV/Excel dışa aktarma yok (`grep -rn csv` boş döndü) |

## Kapsam: bu planda ele alınan 2 gerçek eksik

1. **Personel raporu dışa aktarma yok.** Yöneticiler tabloyu paylaşmak/arşivlemek için ekran
   görüntüsü almak zorunda. `report.js`'teki mevcut veri şekli (`{id, name, n, done, open, can, late}`)
   doğrudan bir CSV satırına dönüşebilir.
2. **Giriş ekranında PIN'i unutan biri için yönlendirme yok.** Kilitlenince "15 dakika sonra
   tekrar deneyin" mesajı doğru ama PIN'i gerçekten unutmuşsa (kilit değil) hiçbir ipucu yok.
   `users.js` zaten bir yöneticinin başka bir kullanıcının PIN'ini değiştirebildiğini gösteriyor
   (`"Yeni PIN" ... "Boş bırakılırsa değişmez."`), yani "bir yöneticiden isteyin" ipucu gerçeğe
   dayanıyor, yeni bir özellik vaat etmiyor.

## Kapsam dışı (bilerek)

- Yetki varsayılanının (`canFor`'da kayıt yoksa `view` + supervisor) RLS ile birebir örtüşüp
  örtüşmediği — SQL/migration dosyaları bu denetimde okunmadı, ayrı bir güvenlik incelemesi gerekir.
- `PLAN.md` madde 6 (Vardiya Kontrolleri ekip ayrımı) — kendi notlarına göre ürün kararı bekliyor,
  bu denetimin bulduğu bir şey değil.

## Kabul kriterleri

- Personel Raporu ekranında her tablonun (Bu hafta / Geçen hafta) yanında bir dışa aktarma
  kontrolü var; tıklanınca tarayıcı o tablonun verisini `;` ayraçlı, UTF-8 BOM'lu bir `.csv`
  dosyası olarak indiriyor; Türkçe karakterler (ğ, ü, ş, ö, ç, İ) Excel'de bozulmadan açılıyor.
- Giriş ekranının PIN modunda, PIN alanının altında sabit bir ipucu metni görünüyor; yönetici
  girişi (e-posta/şifre) modunda görünmüyor.
- Yeni bağımlılık eklenmiyor. Mevcut test/lint/build komutları (`node --test test/*.test.mjs`,
  `npm run lint`, `npm run build`) değişiklik sonrası geçiyor.
