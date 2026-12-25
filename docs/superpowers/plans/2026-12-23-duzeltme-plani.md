# Düzeltme planı (3 aşama)

Kaynak: arayüz analizi ve denetim raporu (taban `65861af`). Dal: `feature/duzeltme-plani`.

**Kapsam dışı:** G3, G4, G8, K8 (istek üzerine). Kort maddeleri: G9, P4, M7 ve arayüz analizindeki Kort bulguları.

## Kurallar
- Kod ve SQL bu dalda; canlı veritabanında hiçbir şey çalıştırılmaz. SQL'i Supabase SQL Editor'de siz çalıştırırsınız.
- Migration'lar `onburo/supabase/migration_v71.sql`'den başlar (v70 main'de Eğitim'e ait), aynısı `schema.sql`'e eklenir.
- Yeni bağımlılık yok. UI metni Türkçe. Doğrulama: `node --test`, `bash test/sql/run.sh`, derleme.

## Aşama 1: Güvenlik
- G1 PIN deneme sayacı tek kilitli fonksiyon (`pin_attempt`)
- G2 Kasa devri güncellemesi yalnız yönetici/süpervizör; fotoğraf yolu denetime girer
- G5 İptal ve oluşturma damgaları sunucuda; `guncel` alanı korunur
- G6 Güvenlik başlıkları
- G7 Next.js yükseltmesi (ayrı dal)
- G10 Fazla tablo yetkileri geri alınır, `search_path` sabitlenir

## Aşama 2: Arayüz ve kullanıcı gözü
- A1–A3 kayıt tabloları, tamamlanan görevler, check-in "Detay"
- A4, A5 gecikenler üstte, "Yeni" 8 saat
- A6–A9 onay sayacı, devir hatası, geri tuşu, "Ata" düğmesi
- A10–A19 yerleşim, adlar, bildirim, çift kayıt, kontrast, emoji, hata ekranı, giriş metni
- K1–K7 tek Devir sayfası, "Çalışma Planım", 7 öğeli menü, not formu, etiketler, onay kartı, rozet tekrarı

## Aşama 3: Performans ve mimari
- P1 RLS çağrıları `(select …)`; P2 tabloya göre yenileme; P3 atama sunucuda tetiklenir
- P5 kod bölme; P6 PDF worker; P7 indeksler; P8 küçük istemci maliyetleri
- M1 eksik şema; M2 CI; M3 yetki SQL testleri; M4 tek görev üretimi ve grup listesi
- M5 dokunulan modülde veri erişimi ayrılır; M6 canlı abonelik ve sayaçlar kancalara; M8 bilerek dokunulmaz

## Sizin yapacaklarınız
- Yedeği doğrulayıp geri yüklemeyi bir kez denemek (M2), ayrı deneme projesi açmak
- Migration'ları sırayla çalıştırmak
