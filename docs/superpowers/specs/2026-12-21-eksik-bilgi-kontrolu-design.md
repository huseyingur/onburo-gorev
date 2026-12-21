# Menü düzeni, Eksik bilgi kontrolü ve Vardiyayı Kapat onay bölümü — Tasarım

Tarih: 2026-12-21 · Onaylayan: ürün sahibi (sohbette "tamam")

## Amaç
Resepsiyon, vardiya içinde PMS "Misafir Rezervasyonları" raporundaki eksik kimlik ve eksik kontak telefonunu takip eder; kontrol yönetici onayıyla kayda geçer. Vardiyayı kapatan kişi, onay bekleyen kontrol ve raporları tek yerden görür.

## Hedefler
1. Yan menü sırası ve yeni "Vardiya" grubu; Acil durum düğmeleri gizli.
2. Yeni kontrol: "Eksik bilgi kontrolü" (Vardiya Kontrolleri sayfasında).
3. Ayar: kontrol edilmeyecek market kodları.
4. Vardiyayı Kapat'ta "Onay bekleyen kontroller ve raporlar" bölümü.

## Hedef dışı
Acil durum sayfalarını silmek (yalnızca gizlenir; `#wiki/acil` adresi çalışmaya devam eder). Mevcut kayıt belgesi / voucher kontrollerinin davranışını değiştirmek. Yeni bağımlılık eklemek.

## Kısıtlar
- Düz JavaScript, Türkçe arayüz, mevcut `ui.js` bileşenleri, CSS değişkenleri.
- Migration v69 elle Supabase SQL Editor'de çalıştırılır; canlı veritabanına dokunulmaz. `schema.sql` v69'a kadar güncel tutulur (`supabase/CLAUDE.md` okunacak).
- Onay kuralı `lib/onay.js` ile `onay_sira()` / `onaya_gonder` / `onay_karar` aynı kalır; yeni tür eklenir.
- Excel'de kimlik ve telefon dolu ise maskeli gelir (`***0X***`); kontrol "dolu / boş"tur, değer okunmaz veya saklanmaz.

## Yaklaşımlar
- **A (seçilen):** Kayıt belgesi kontrolünün oturum modelini izleyen yeni oturum türü (`eb_sessions`, `eb_entries`), mevcut onay akışına yeni tür olarak bağlanır. Artısı: tanıdık akış, onay / PDF altyapısı yeniden kullanılır. Eksisi: yeni tablolar ve migration.
- B: Mevcut `kb_sessions`'a tür sütunu eklemek. Kayıt belgesi mantığını karıştırır, riskli.
- C: Oturumsuz, yalnızca tarayıcıda liste. Onay ve geçmiş olmaz; istek bunu gerektiriyor.

## Tasarım
### 1. Menü
`PAGES` (shell.js) yeniden gruplanır. Sıra: Bugün, Haftalık Operasyon, Grup Operasyonları → grup **Vardiya** (Vardiya Görevleri, Vardiya Devir Notları, Vardiyayı Kapat, Vardiya Kontrolleri*) → Duyuru Merkezi, Shift, Kort Rezervasyon. Diğer gruplar (Görevler, Personel yönetimi, Planlama, Sistem) aynı kalır. Bilgi Merkezi menüde kalmaz mı, kalır mı: *mevcut yerinde (Günlük grubunda) bırakılır* (varsayım). Kırmızı Acil düğmesi yan menü ve üst çubukta gizlenir. Alt çubuk (`BOTTOM`) değişmez.
*Vardiya Kontrolleri'nin Vardiya grubuna konması builder kararıdır.

### 2. Eksik bilgi kontrolü
- Yeni oturum: PMS Excel yüklenir (`parsePms`, sütunlar adına göre; `TC Kimlik No`, `Pasaport No`, `Market`, `Kontak Telefonu` eklenir). Market ayarındaki kodlar elenir.
- Eksik kimlik = TC Kimlik No **ve** Pasaport No boş. Eksik telefon = Kontak Telefonu boş. Satır kişi başınadır (Rez Id gruplanabilir); iki eksikten biri olan satır listelenir.
- Satır işlemleri: Tamamlandı işareti, "neden eksik" notu. Kim / ne zaman kaydedilir.
- "Kontrolü bitir": güncel rapor (ikinci Excel) istenir. Tamamlandı satırları yeni raporda dolu mu kontrol edilir. Hâlâ eksik olanlar "Doğrulanamadı" olarak işaretlenir; bitirmeyi engellemez ama raporda ve onay ekranında görünür.
- Sonra PDF rapor (mevcut `lib/pdf.js` modeli; özet, tarih-saat, kontrol eden, onaylayan) ve `onaya_gonder` ile onay. Onaylayan: süpervizör ve üstü (mevcut sıra). Yetki modülü `checkin`.
- Saf mantık `lib/eksik/` altında (Node testli): sütun okuma, eleme, eksik tespiti, güncel rapor karşılaştırması, rapor modeli.

### 3. Ayar
`checkin_settings` içinde `excluded_markets` (başlangıç: MICE, CASINO). Listede olmayan market otomatik kontrol edilir. Yüklenen dosyada ayarda olmayan yeni market kodu varsa bilgi notu gösterilir. Ayarı yalnızca yönetici / süpervizör değiştirir (mevcut `edit` kuralı).

### 4. Vardiyayı Kapat
`CloseScreen` üstüne "Onay bekleyen kontroller ve raporlar" kartı: `bekliyor` durumundaki kayıt belgesi, voucher ve eksik bilgi oturumları. Süpervizör ve üstü hepsini, diğerleri kendi gönderdiklerini görür. Satır: tür, tarih, gönderen, bağlantı (`#checkin` ilgili oturuma, PDF indirme). Kapatmayı engellemez.

### 5. Veritabanı (v69)
`eb_sessions` (id, created_by, kontrol_tarihi, status, pms özet, submitted_*, decided_*, durum_notu), `eb_entries` (session_id, satır anahtarı, tamamlandı, neden, kim / ne zaman), `onaya_gonder` / `onay_karar` / iptal akışına `eksik` türü, `excluded_markets` ayarı, RLS (checkin modülü), `revoke all … from public, anon, authenticated` sonra açık grant. Saklama süresi mevcut temizlik kuralına bağlanır.

## Builder'a bırakılanlar
Tablo ve sütun adları, satır anahtarı, PDF yerleşimi, Vardiya Kontrolleri'nin menüdeki sırası, bildirim sayacının (`onayCount`) yeni türü sayması.

## Doğrulama
`node --test test/*.test.mjs` (yeni `eksik.test.mjs` dahil), `schema-sync` testi, `npm run build`. Migration canlıya uygulanmaz; kullanıcı elle çalıştırır (deploy öncesi).
