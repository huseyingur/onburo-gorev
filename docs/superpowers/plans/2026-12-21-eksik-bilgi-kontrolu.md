# Menü düzeni, Eksik bilgi kontrolü ve Vardiyayı Kapat onay bölümü — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Yan menüyü yeniden düzenlemek, PMS Excel'inden eksik kimlik / telefon kontrolü (oturum, Tamamlandı, güncel rapor doğrulaması, PDF, onay) eklemek ve Vardiyayı Kapat'ta onay bekleyenleri göstermek.

**Architecture:** Saf mantık `lib/eksik/` ve `lib/nav.js` altında (Node testli). Yeni oturum türü `eb_sessions` / `eb_entries` (migration v69), mevcut `onaya_gonder` / `onay_karar` akışına `eksik` türü olarak bağlanır. UI `app/eksik.js`, `CheckinPage`'e üçüncü bölüm olarak girer.

**Tech Stack:** Next.js 14 (App Router), düz JavaScript, Supabase (Postgres, RLS), jsPDF (`lib/pdf.js`), `node --test`.

**Spec:** `docs/superpowers/specs/2026-12-21-eksik-bilgi-kontrolu-design.md`

## Global Constraints

- UI metni ve kod yorumları Türkçe. Yeni bağımlılık yok. Mevcut dosyalarda ilgisiz yeniden biçimlendirme yok.
- Hook kullanan dosyalar `'use client'` ile başlar. Yazmalarda `.select('id')` ile 0 satır kontrolü (RLS). Geri bildirim: `toast()`, `ask()`, `Msg`, `errText()`.
- Stil: `globals.css` değişkenleri ve mevcut sınıflar (`btn`, `card`, `badge`, `notice`, `rtable`…); hex renk yok.
- Veritabanı: migration **v69** + aynı SQL `schema.sql`'e; yeni tablo `revoke all … from public, anon, authenticated` ile başlar, sonra açık `grant`; fonksiyonlar `security definer set search_path = public`; `onaya_gonder` / `onay_karar` tam `create or replace` ile yeniden yazılır (parça parça `replace` yok). Migration başına uygulama sırası notu (SQL önce, sonra deploy). Canlı veritabanına SQL çalıştırılmaz, `main`'e push yok.
- Kimlik / telefon değeri okunmaz, saklanmaz; yalnızca dolu / boş bilgisi.
- Onay sırası (`lib/onay.js` ↔ `onay_sira()`) değişmez.
- Çalışma dizini komutları `onburo/` içinden: `node --test test/*.test.mjs`, `npm run build`.

## Review Focus

1. Excel'de `Kontak Telefonu`, `TC Kimlik No` veya `Pasaport No` sütunu hiç yok → "herkes eksik" ya da "kimse eksik" değil, açık hata mesajı (Task 3, 2).
2. `Market` boş, küçük harf veya boşluklu (`" mice "`) → karşılaştırma büyük/küçük harf ve boşluktan bağımsız; boş market kontrol edilir (Task 3).
3. Aynı rezervasyonda aynı odada iki misafir / aynı isim iki kez → satır anahtarları benzersiz ve iki yüklemede aynı kalır (Task 3).
4. Tamamlandı işaretlenen kişi güncel raporda yok (çıkış yapmış) → sessizce "tamam" sayılmaz, "Güncel raporda bulunamadı" (Task 3).
5. Tamamlandı kaydı hiç yokken "Kontrolü bitir" → güncel rapor istenmez, doğrudan onaya gider (Task 6).

---

### Task 1: Menü sırası ve Acil düğmelerinin gizlenmesi

**Files:**
- Create: `onburo/lib/nav.js`, `onburo/test/nav.test.mjs`
- Modify: `onburo/app/shell.js` (`PAGES` sırası, `sections` üretimi, Acil bağlantıları)

**Interfaces:**
- Produces: `navBlocks(keys: string[], pages: object, group: string) -> Array<{ sub: string|null, keys: string[] }>` — `keys` içindeki sırayı koruyarak `pages[k].group === group` olanları, art arda aynı `pages[k].sub` değerini paylaşanlar tek blokta olacak biçimde döndürür.

Karar: "Vardiya" ayrı grup başlığı değil, Günlük grubunun içinde girintili alt bölümdür; böylece istenen sıra (Duyuru, Shift, Kort Vardiya'dan sonra) korunur. `PAGES` sırası: `mine`, `ops`, `groups`, `shift`, `handover`, `kapat`, `checkin` (bu dördü `sub: 'Vardiya'`), `bilgi`, `plan`, `kort`, `wiki`. Etiketler değişmez.

- [ ] **Step 1: `test/nav.test.mjs` yaz:** `navBlocks(['mine','shift','handover','bilgi'], pages, 'Günlük')` → `[{sub:null,keys:['mine']},{sub:'Vardiya',keys:['shift','handover']},{sub:null,keys:['bilgi']}]`; `sub` hiç yoksa tek blok; başka gruptaki anahtarlar elenir.
- [ ] **Step 2:** `node --test test/nav.test.mjs` → FAIL (modül yok).
- [ ] **Step 3: `lib/nav.js` içinde `navBlocks` yaz** (tek geçiş, art arda aynı `sub` birleşir).
- [ ] **Step 4:** Test PASS.
- [ ] **Step 5: `shell.js`:** `PAGES` sırasını/`sub` alanlarını uygula; `sections` içinde `navBlocks` ile render et (`sub` varsa küçük başlık `<div className="navsub">` + girintili bağlantılar; gerekli minimal stil `globals.css`'e eklenir); `#wiki/acil` kırmızı düğmesini yan menüden (`sideacil`) ve üst çubuktan kaldır (adres çalışmaya devam eder).
- [ ] **Step 6:** `npm run build` temiz; tüm testler PASS.
- [ ] **Step 7: Commit** `git add onburo/lib/nav.js onburo/test/nav.test.mjs onburo/app/shell.js onburo/app/globals.css && git commit -m "Menü: Vardiya alt bölümü, yeni sıra, Acil düğmeleri gizli"`

### Task 2: PMS okuyucuya Market, TC, Pasaport, Rez Id sütunları

**Files:**
- Modify: `onburo/lib/checkin/pms.js`
- Test: `onburo/test/eksik.test.mjs` (oluşturulur; Task 3 de buraya ekler)

**Interfaces:**
- Produces: `parsePms` satırlarına eklenen alanlar: `market: string`, `tc: string | undefined`, `passport: string | undefined`, `rez_id: string`. `tc` / `passport` listede sütun yoksa `undefined` (mevcut `phone` kuralı gibi).

Sütun adları (`COLS`): `market: ['Market', 'Pazar']`, `tc: ['TC Kimlik No', 'TC Kimlik', 'TCKN']`, `passport: ['Pasaport No', 'Pasaport']`, `rezId: ['Rez Id', 'Rez No', 'Rezervasyon No']`.

- [ ] **Step 1: Test:** `sheetOf(headers, rows)` yardımcısı (1 tabanlı sütunlu `{ cells: Map('satır:sütun') }`) ile; sentetik veri (gerçek misafir adı kullanma): başlıklar `Oda No, Misafir Adı, Market, TC Kimlik No, Pasaport No, Kontak Telefonu, Rez Id`. Beklenen: `market 'MICE'`, `rez_id '97084682'` (sayı hücresi `97084682.0` → `'97084682'`), sütun yoksa `tc === undefined`. Mevcut `checkin.test.mjs` / `kayit.test.mjs` değişmeden geçmeli.
- [ ] **Step 2:** FAIL.
- [ ] **Step 3: `COLS` ve satır nesnesini genişlet** (`phone` gibi: sütun yoksa `undefined`; `rez_id` `.0` sonekini atar).
- [ ] **Step 4:** `node --test test/*.test.mjs` hepsi PASS.
- [ ] **Step 5: Commit** `git commit -m "PMS okuyucu: Market, TC, Pasaport, Rez Id sütunları"`

### Task 3: Eksik tespiti ve güncel rapor doğrulaması (saf mantık)

**Files:**
- Create: `onburo/lib/eksik/eksik.js`
- Modify: `onburo/test/eksik.test.mjs`

**Interfaces:**
- Consumes: Task 2 satır alanları.
- Produces:
  - `isBlank(v: unknown) -> boolean` — boş, yalnız boşluk veya `-` → true.
  - `keyRows(rows) -> Array<{ key: string, row }>` — anahtar `` `${rez_id || room_no}|${harfsiz-normalize(guests)}` ``; aynı anahtar tekrarlanırsa `#2`, `#3` eklenir (sıra korunur).
  - `findMissing(rows, excludedMarkets: string[]) -> { items: Item[], checked: Record<string, number>, excluded: Record<string, number> }`; `Item = { key, room_no, guest, agency, market, rez_id, arrival, eksik: Array<'kimlik'|'telefon'> }`. Eksik kimlik = `tc` ve `passport` ikisi de boş; eksik telefon = `phone` boş. Market karşılaştırması büyük/küçük harf ve boşluktan bağımsız; elenen marketler `excluded` sayacına gider. `tc`+`passport` sütunlarının ikisi de `undefined` ise `Error('Listede TC Kimlik / Pasaport sütunu yok.')`; `phone === undefined` ise `Error('Listede Kontak Telefonu sütunu yok.')`.
  - `verifyCompleted(items: Item[], entries: Array<{ satir_key: string, tamamlandi: boolean }>, freshRows) -> Array<{ key: string, sonuc: 'dolu'|'hala_eksik'|'bulunamadi', eksik: string[] }>` — yalnızca `tamamlandi` olanlar için; kişi güncel listede yoksa `bulunamadi`; varsa özgün `eksik` alanlarından hâlâ boş olanlar `eksik`'te, hiçbiri kalmadıysa `dolu`.

- [ ] **Step 1: Testler** (`eksik.test.mjs`, sentetik satırlar): market elemesi (`['MICE','casino']`, `' mice '` elenir, boş market kontrol edilir); kimlik yalnız ikisi de boşsa eksik; telefon boşsa eksik; `'-'` boş sayılır; sütun yoksa iki hata mesajı; aynı rezervasyon iki aynı isim → iki farklı anahtar ve ikinci yüklemede aynı anahtarlar; `verifyCompleted` üç sonuç (dolu, hala_eksik, bulunamadi) ve `tamamlandi:false` girişlerin atlanması.
- [ ] **Step 2:** `node --test test/eksik.test.mjs` FAIL.
- [ ] **Step 3: `lib/eksik/eksik.js` içinde dört fonksiyonu yaz**; isim normalizasyonu için `lib/checkin/text.js` `key` kullanılır.
- [ ] **Step 4:** PASS (tümü).
- [ ] **Step 5: Commit** `git commit -m "Eksik bilgi mantığı: tespit ve güncel rapor doğrulaması"`

### Task 4: PDF rapor modeli

**Files:**
- Create: `onburo/lib/eksik/report.js`
- Modify: `onburo/test/eksik.test.mjs`

**Interfaces:**
- Consumes: `Item`, `verifyCompleted` çıktısı (Task 3); model biçimi `lib/kayit/report.js` ile aynı (`title`, `fileName`, `status`, `summary`, `meta`, `sections` — `head`, `rows`, `empty`).
- Produces: `eksikReport({ sess, items, entries, nameOf, now }) -> model` — `sess` alanları: `kontrol_tarihi`, `status`, `submitted_by/at`, `decided_by/at`, `durum_notu`, `created_by`, `guncel` (doğrulama dizisi, `null` olabilir); `entries`: `{ satir_key, tamamlandi, neden, updated_by, updated_at }`. `fileName = eksik-bilgi-kontrol-${kontrol_tarihi}.pdf`. Özet: Kontrol edilen kişi, Tamamlandı, Doğrulandı, Doğrulanamadı, Tamamlanmadı. Bölümler: "Doğrulanamadı" (Oda, Misafir, Eksik, Güncel sonuç, Neden), "Tamamlanmadı", "Tamamlananlar". Meta: kontrol tarihi, rapor tarih-saati, kontrolü yapan(lar), onaya gönderen, onaylayan, yönetici notu.

- [ ] **Step 1: Test:** küçük `items` + `entries` + `guncel` ile özet sayıları, bölüm satır sayıları, `fileName`, onaylanmamışta `Onaylayan` `'—'`.
- [ ] **Step 2:** FAIL. **Step 3:** `eksikReport` yaz. **Step 4:** PASS.
- [ ] **Step 5: Commit** `git commit -m "Eksik bilgi kontrolü: PDF rapor modeli"`

### Task 5: Migration v69 ve schema.sql

**Files:**
- Create: `onburo/supabase/migration_v69.sql`
- Modify: `onburo/supabase/schema.sql`

Önce `onburo/supabase/CLAUDE.md` okunur.

**Interfaces:**
- Produces (SQL): tablolar `eb_sessions(id, created_at, created_by default auth.uid(), kontrol_tarihi date, items jsonb not null default '[]', guncel jsonb, status text default 'acik' check in ('acik','bekliyor','onaylandi','geri','iptal'), submitted_by, submitted_at, decided_by, decided_at, durum_notu text not null default '')`, `eb_entries(id, session_id → eb_sessions on delete cascade, satir_key text, tamamlandi boolean not null default false, neden text not null default '', updated_by default auth.uid(), updated_at default now(), unique(session_id, satir_key))`; RPC `eb_iptal(p_id uuid, p_not text)` (`kb_iptal` ile aynı yetki: admin / supervisor rolü, sebep zorunlu, yalnız `acik` / `geri`); `onaya_gonder` ve `onay_karar` `p_tur = 'eksik'` dalıyla tam yeniden yazım (`eksik`: `eb_sessions`, durum `acik`/`geri` → `bekliyor`; karar `who` = created_by, submitted_by, `eb_entries.updated_by`); `checkin_settings` için `excluded_markets` satırı (`'["MICE","CASINO"]'::jsonb`, `on conflict do nothing`).
- RLS: okuma `has_perm('checkin','view')`; oturum ekleme `has_perm('checkin','add') and created_by = auth.uid()`; `guncel` sütunu güncelleme yalnızca `status in ('acik','geri')` iken ve `has_perm('checkin','add')`; `eb_entries` ekleme / güncelleme oturum `acik` / `geri` iken `has_perm('checkin','add')`; durum sütunları istemciye açık değil. `kb_*` ile aynı `grant` kalıbı (sütun bazlı update).

- [ ] **Step 1:** Mevcut `kb_*` RLS/grant bloklarını (`schema.sql` ~1976–2013 ve ~2120+) ve saklama temizliği (`checkin` saklama / cron fonksiyonu; `grep -n "retention" supabase/schema.sql`) oku; `kb_sessions` temizliğe dahilse `eb_sessions` aynı kurala eklenir.
- [ ] **Step 2: `migration_v69.sql` yaz**; üstte "SQL önce, sonra deploy" notu.
- [ ] **Step 3:** Aynı SQL'i `schema.sql`'e ekle (`onaya_gonder` / `onay_karar` mevcut tanımları yeni tam tanımla değiştirilir).
- [ ] **Step 4:** `node --test test/schema-sync.test.mjs` PASS. SQL yerel PostgreSQL ile denenebilirse `bash test/sql/run.sh` çalıştırılır; denenemiyorsa sonuç raporda söylenir. Canlıya uygulanmaz.
- [ ] **Step 5: Commit** `git commit -m "v69: eksik bilgi kontrolü tabloları, onay akışına eksik türü"`

### Task 6: Eksik bilgi kontrolü ekranı ve ayar

**Files:**
- Create: `onburo/app/eksik.js`
- Modify: `onburo/app/checkin.js` (`CheckinPage` bölümleri, `loadSettings`, `SettingsTab`), `onburo/app/checkin-onay.js`, `onburo/app/page.js` (`onayCount`)

**Interfaces:**
- Consumes: Task 2–5.
- Produces: `export function EksikScreen({ c, initialId = null, excludedMarkets }) -> JSX`; `loadSettings()` sonucuna `excludedMarkets: string[]` (varsayılan `['MICE','CASINO']`); `CheckinPage` seçeneklerine `['eksik', 'Eksik bilgi kontrolü']`.

Davranış (kayıt belgesi `kayit.js` düzeni örnek): **Başlangıç** — `.xlsx` yükle (`readWorkbook`, `parsePms(…, { required: ['room','guests'] })`), `findMissing` ile `items`; kontrol tarihi `modeDate`; "Kontrol edilen marketler / elenenler" özet satırı; `eb_sessions` insert. **Oturum** — tablo: Oda, Misafir, Market, Eksik (Kimlik / Telefon rozetleri), Tamamlandı kutusu, Neden alanı; her değişiklikte `eb_entries` upsert (`onConflict: 'session_id,satir_key'`, `.select('id')`, 0 satır kontrolü); 15 sn'de bir yenileme. **Bitir:** `tamamlandi` kayıt yoksa doğrudan `rpc('onaya_gonder', { p_tur: 'eksik', p_id })`; varsa güncel `.xlsx` istenir → `verifyCompleted` → sonuç `eb_sessions.guncel`'e yazılır → `hala_eksik` / `bulunamadi` varsa `ask()` ile "N kişi doğrulanamadı; yine de onaya gönderilsin mi?" → onaya gönder. Onay: `OnayBar tur="eksik"`; iptal `rpc('eb_iptal')` (yönetici / süpervizör); PDF `savePdf(eksikReport(…))`. `OnayBekleyenler` ve `page.js` `onayCount` `eb_sessions`'ı da sayar / listeler (mode `'eksik'`, tür "Eksik bilgi kontrolü"). Ayar: `SettingsTab`'e "Kontrol edilmeyecek marketler" alanı (virgüllü, büyük harfe çevrilir); `checkin_settings` upsert'ü 4 satıra çıkar ve `data.length !== 3` denetimi `!== 4` olur.

- [ ] **Step 1:** `kayit.js` (`Start`, `Session`, `Check`) ve `checkin-onay.js` okunur; `grep -n "SettingsTab" app/*.js` ile ayar sekmesinin nerede görüntülendiği bulunur.
- [ ] **Step 2:** `EksikScreen` (Başlangıç, Oturum, Bitir, PDF, iptal) yazılır; mantık yalnız `lib/eksik/*` fonksiyonlarını çağırır, burada yeni kural yazılmaz.
- [ ] **Step 3:** `CheckinPage`, `loadSettings`, `SettingsTab`, `OnayBekleyenler`, `page.js` sayacı güncellenir.
- [ ] **Step 4:** `npm run build` temiz; `node --test test/*.test.mjs` PASS; `npm run dev` ile `Eksik bilgi kontrolü` bölümü kullanıcının Excel örneğiyle (yerel dosya; depoya eklenmez) elle denenir — veritabanı v69 uygulanmadıkça kaydetme hatası görülür, bu raporda belirtilir.
- [ ] **Step 5: Commit** `git commit -m "Vardiya kontrolleri: Eksik bilgi kontrolü ekranı ve market ayarı"`

### Task 7: Vardiyayı Kapat'ta onay bekleyen kontroller

**Files:**
- Modify: `onburo/app/checkin-onay.js` (ortak yükleyici), `onburo/app/devir.js` (`CloseScreen`), `onburo/app/checkin.js` (açılış hedefi)

**Interfaces:**
- Produces: `export function usePendingChecks(c) -> { list: Array<{ mode: 'voucher'|'kayit'|'eksik', id, tur, kontrol_tarihi, submitted_by, submitted_at }> | null, err: string }` (`OnayBekleyenler` bunu kullanır; yineleme kalmaz); `export function PendingChecksCard({ c })` (`devir.js`'te `CloseScreen`'in en üstünde). Görünürlük: `sira(c.me) >= 2` hepsini, diğerleri yalnız `submitted_by === c.me.id`; liste boşsa kart "Onay bekleyen kontrol yok" der. Bağlantı `#checkin/<mode>/<id>`; `CheckinPage` bu adresi (`useHashRest` / `splitHash`, `lib/hash.js`) açılışta `target` olarak okur. Kapatmayı engellemez.

- [ ] **Step 1:** `lib/hash.js` testi (`test/` içinde varsa) veya `splitHash`'ın `checkin/eksik/<id>` için beklenen çıktısı sabitlenir; gerekirse küçük test eklenir.
- [ ] **Step 2:** `usePendingChecks` çıkarılır, `OnayBekleyenler` ona geçer; `PendingChecksCard` yazılır ve `CloseScreen`'e eklenir; `CheckinPage` hash hedefini okur.
- [ ] **Step 3:** `npm run build` temiz; testler PASS; elle: kartın bağlantısı ilgili oturumu açar, PDF düğmesi orada.
- [ ] **Step 4: Commit** `git commit -m "Vardiyayı Kapat: onay bekleyen kontroller kartı"`

### Task 8: Dokümantasyon ve son doğrulama

**Files:**
- Modify: `CLAUDE.md` (kök), `PROJECT.md` (ilgili bölüm; `grep -n '^## '`)

- [ ] **Step 1:** `CLAUDE.md` haritasına `app/eksik.js`, `lib/eksik/`, `lib/nav.js`; "latest: v69", "Next migration is v70" ve "Check-in reports" notuna `eksik` türü (`eb_*` durumu yalnız `onaya_gonder`, `onay_karar`, `eb_iptal` ile değişir) eklenir; `PROJECT.md` aynı değişiklikleri kısaca yansıtır.
- [ ] **Step 2:** `cd onburo && node --test test/*.test.mjs && npm run build` — ikisi de temiz.
- [ ] **Step 3: Commit** `git commit -m "Doküman: eksik bilgi kontrolü, v69, menü"`
- [ ] **Step 4:** Kullanıcıya rapor: ne değişti (1–3 satır), v69'un deploy'dan **önce** elle çalıştırılması, push yapılmadığı (dal `feature/eksik-bilgi-kontrolu`).

## Self-review notu

Spec kapsamı: menü (T1), kontrol (T2–T6), ayar (T6), kapat kartı (T7), v69 (T5), doküman (T8). Tasarımdan iki sapma: "Vardiya" ayrı grup yerine Günlük içinde alt bölüm (istenen sıra korunsun diye); yeni market uyarısı yerine "kontrol edilen / elenen market" özeti (elenmeyen her market zaten otomatik kontrol edildiğinden). Tür adları tutarlı: `Item`, `findMissing`, `verifyCompleted`, `eksikReport`, `usePendingChecks`, `PendingChecksCard`, mode `'eksik'`, tablo `eb_*`.
