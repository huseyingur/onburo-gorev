# Arayüz yenileme planı

Her aşama ayrı teslim edilir ve ayrı yayınlanır.

## 1. Sayfa adları (yapıldı)
- Operasyon Merkezi → Haftalık Operasyon
- Vardiya Devir Kayıtları → Vardiya Devir Notları
- Check-in Kontrol → Vardiya Kontrolleri

## 2. Ana sayfa (yapıldı; migration_v49)
- Sol: günün özeti · Orta: görevlerim + "Görev ekle" · Sağ: iletişim sorumluları · Alt: vardiya notları
- Telefonda sıra: görevler, iletişim sorumluları, notlar, özet
- İletişim sorumluları kartı Vardiya Görevleri'nden kaldırılır
- Misafir Talep ve Takip menüden kalkar (ana sayfadaki "Görev ekle" hazır olunca)

## 3. İletişim sorumluları (yapıldı; migration_v50)
- Yönetici sorumluyu elle değiştirebilir; otomatik atama bunu ezmez
- Pasife alma (var) ve silme (yeni)
- Veritabanı değişikliği gerekir (v49)

## 4. Menü düzeni (yapıldı)
- Görevler: Yeni görev ekle, Hızlı şablonlar, Tekrarlayan görevler, İletişim sorumluları, Atanmamış, Otomatik atama ayarları
- Shift planlama: İzin istekleri, Otomatik planlama ve ayarları (Shift sayfasından taşınır)
- Personel Raporu, Haftalık Operasyon Kurulum

## 5. Rol yetkileri (veritabanında da engellenir)
- Ana sayfa herkese açık
- Ayarlanabilir: Shift, Vardiya Görevleri, Vardiya Devir Notları, Grup Operasyonları, Vardiya Kontrolleri, Kort Rezervasyon, Duyuru Merkezi

## 6. Vardiya Kontrolleri: kullanıcı grubuna göre ayrım
- Ekipler: Resepsiyon, Bellboy-Buggy, Rezidans
- Her ekibin kontrol listesi netleşince yapılır
