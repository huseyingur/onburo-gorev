# UX Takip Düzeltmeleri Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Personel raporuna CSV dışa aktarma eklemek ve giriş ekranına PIN'i unutan kullanıcı için bir yönlendirme ipucu eklemek.

**Architecture:** İki bağımsız, küçük değişiklik. Her ikisi de mevcut desenleri izler: dışa aktarma saf bir fonksiyon + `Blob`/`URL.createObjectURL` indirme tetikleyicisi (bkz. `lib/planexport.js` + `app/planexcel.js`), giriş ipucu ise `hint` class'lı statik bir metin satırı (bkz. `app/plan.js`'teki kullanım).

**Tech Stack:** Next.js (App Router, plain JS), Supabase'e dokunulmuyor, test: `node:test` + `node:assert/strict` (`test/*.test.mjs`, CI zaten bu glob'u çalıştırıyor).

**Spec:** `docs/superpowers/specs/2027-01-02-ux-takip-duzeltmeler.md`

## Global Constraints

- Yeni bağımlılık yok (`package.json` değişmiyor).
- UI metni Türkçe.
- CSV ayracı `;` (Türkçe Excel'in ondalık virgülüyle çakışmaması için), dosya UTF-8 BOM (`\uFEFF`) ile başlar.
- Doğrulama: `node --test test/*.test.mjs`, `npm run lint`, `npm run build` — hepsi değişiklik sonrası geçmeli.
- Test dosyaları `test/<isim>.test.mjs` adında, üstte `// Çalıştırma: cd onburo && node --test test/<isim>.test.mjs` yorum satırıyla (mevcut dosyaların hepsinde bu desen var).

## Review Focus

- Boş rapor: o haftaya ait hiç aktif personel yoksa `reportCsv` çökmeden yalnızca başlık satırını döndürmeli (Task 1, adım 1'deki test).
- Noktalı virgül/tırnak içeren isim: personel adı `;` veya `"` içeriyorsa CSV satırı bozulmamalı, alan tırnak içine alınmalı (Task 1, adım 1'deki test).
- Türkçe karakterler: BOM olmadan Excel "ğ/ü/ş/ö/ç/İ" karakterlerini bozuk gösterir; üretilen metnin ilk karakterinin BOM olduğu test edilir (Task 1, adım 1'deki test).
- Yönetici modu (e-posta/şifre) açıkken PIN ipucunun görünmemesi: ipucu yalnızca `mode === 'pin'` iken render edilmeli, aksi halde yöneticiye anlamsız bir metin gösterilir (Task 2, manuel doğrulama adımı).
- Var olmayan bir özelliği vaat etmemek: ipucu metni "PIN'inizi sıfırlayabilirsiniz" gibi kendi kendine bir akış ima etmemeli, yalnızca "bir yöneticiden isteyin" demeli — bu zaten `users.js`'teki gerçek admin akışıyla eşleşiyor, ayrı bir doğrulama gerekmez (spec'te kanıtlandı).

---

### Task 1: Personel raporuna CSV dışa aktarma

**Files:**
- Create: `onburo/lib/reportcsv.js`
- Modify: `onburo/app/report.js`
- Test: `onburo/test/reportcsv.test.mjs`

**Interfaces:**
- Produces: `reportCsv(title: string, rows: {id, name, n, done, open, can, late}[]) -> string`. Satır biçimi `app/report.js`'teki `ReportTable`'ın zaten ürettiği nesneyle birebir aynı — dönüşüm yok, doğrudan geçirilir. Dönen string `\uFEFF` ile başlar, ilk satır `Personel;Toplam;Tamamlanan;Açık;İptal;Geciken`, sonraki satırlar `name;n;done;open;can;late` sırasıyla, `\r\n` ile ayrılmış.
- Consumes (Task 2'den bağımsız, var olan kod): `app/report.js`'teki `Report` bileşeninin zaten hesapladığı `rows` dizisi ve `fmtD`/`addDays` (dosya adı için tarih biçimlendirme, zaten import edilmiş).

- [ ] **Step 1: Write the failing test**

```js
// test/reportcsv.test.mjs
// Çalıştırma: cd onburo && node --test test/reportcsv.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { reportCsv } from '../lib/reportcsv.js';

test('reportCsv: başlık satırı ve BOM', () => {
  const out = reportCsv('Bu hafta', []);
  assert.equal(out.charCodeAt(0), 0xFEFF);
  assert.equal(out.slice(1).split('\r\n')[0], 'Personel;Toplam;Tamamlanan;Açık;İptal;Geciken');
});

test('reportCsv: satır sırası COLS ile eşleşir', () => {
  const rows = [{ id: 1, name: 'Ayşe Demir', n: 5, done: 3, open: 1, can: 1, late: 0 }];
  const lines = reportCsv('Bu hafta', rows).slice(1).split('\r\n');
  assert.equal(lines[1], 'Ayşe Demir;5;3;1;1;0');
});

test('reportCsv: noktalı virgül veya tırnak içeren ad tırnaklanır', () => {
  const rows = [{ id: 1, name: 'Ali "Can"; Oğlu', n: 1, done: 0, open: 1, can: 0, late: 0 }];
  const line = reportCsv('Bu hafta', rows).slice(1).split('\r\n')[1];
  assert.equal(line, '"Ali ""Can""; Oğlu";1;0;1;0;0');
});

test('reportCsv: boş liste yalnızca başlık verir', () => {
  const out = reportCsv('Bu hafta', []);
  assert.equal(out.slice(1).split('\r\n').filter(Boolean).length, 1);
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `cd onburo && node --test test/reportcsv.test.mjs`
Expected: FAIL — `Cannot find module '../lib/reportcsv.js'`

- [ ] **Step 3: Implement `reportCsv(title, rows)` in `onburo/lib/reportcsv.js`**

`COLS` sırası `app/report.js` ile aynı olmalı: `[['n','Toplam'],['done','Tamamlanan'],['open','Açık'],['can','İptal'],['late','Geciken']]`. Bir alan `;`, `"` veya satır sonu içeriyorsa tırnak içine alınıp içindeki `"` karakterleri `""` olarak ikiye katlanır (standart CSV kaçışı). `title` parametresi şu an dosya içeriğinde kullanılmıyor (dosya adı Task içinde `app/report.js` tarafında kuruluyor) — yalnızca imzada duruyor, ileride bir başlık satırı eklenmek istenirse yer tutar.

- [ ] **Step 4: Run test to verify it passes**

Run: `cd onburo && node --test test/reportcsv.test.mjs`
Expected: PASS (4/4)

- [ ] **Step 5: Commit**

```bash
git add onburo/lib/reportcsv.js onburo/test/reportcsv.test.mjs
git commit -m "personel raporu: CSV üretimi için saf fonksiyon"
```

- [ ] **Step 6: Modify `onburo/app/report.js`**

`ReportTable({ rows, title })` imzasına bir `filename` prop'u ekle (ör. `personel-raporu-${from}.csv`, çağıran `table()` fonksiyonu içinde `fmtD` değil ham `from`/`addDays` tarihiyle kurulur). `<h2>{title}</h2>` satırının yanına bir buton ekle: tıklanınca `reportCsv(title, rows)` çağrılır, `app/planexcel.js`'teki indirme deseni birebir izlenir — `new Blob([csv], { type: 'text/csv;charset=utf-8' })` → `URL.createObjectURL` → geçici `<a>` → `click()` → `remove()` → `setTimeout(() => URL.revokeObjectURL(url), 1000)`. `reportcsv.js`'i `app/report.js`'e import et.

- [ ] **Step 7: Run lint and build**

Run: `cd onburo && npm run lint && npm run build`
Expected: her ikisi de hatasız biter

- [ ] **Step 8: Manual verification**

`npm run dev`, `#report` sayfasını aç, her iki tablonun (Bu hafta / Geçen hafta) yanındaki dışa aktarma butonuna tıkla, inen `.csv` dosyasını Excel'de (veya LibreOffice Calc'ta) açıp Türkçe karakterlerin ve sütunların doğru geldiğini gözle doğrula.

- [ ] **Step 9: Commit**

```bash
git add onburo/app/report.js
git commit -m "personel raporu: CSV dışa aktarma butonu"
```

---

### Task 2: Giriş ekranına PIN kurtarma ipucu

**Files:**
- Modify: `onburo/app/login.js`

**Interfaces:**
- Consumes: yok (yalnızca statik JSX; `app/login.js`'teki var olan `mode` state'i kullanılır, yeni state eklenmez).
- Produces: yok (başka bir task bu değişikliğe bağımlı değil).

- [ ] **Step 1: Modify `onburo/app/login.js`**

PIN alanının bulunduğu `<Field label="PIN">...</Field>` bloğunun hemen altına, yalnızca `mode === 'pin'` iken render edilecek şekilde ekle: `<p className="hint">PIN'inizi unuttuysanız bir yöneticiden sıfırlamasını isteyin.</p>` — `hint` class'ı `app/plan.js`'te zaten aynı amaçla kullanılıyor, yeni bir CSS kuralı gerekmez.

- [ ] **Step 2: Run lint**

Run: `cd onburo && npm run lint`
Expected: hatasız biter

- [ ] **Step 3: Manual verification**

`npm run dev`, giriş ekranını aç: PIN modunda ipucu satırının PIN alanının altında göründüğünü, "Yönetici girişi" linkine tıklayıp e-posta/şifre moduna geçince ipucunun kaybolduğunu doğrula.

- [ ] **Step 4: Commit**

```bash
git add onburo/app/login.js
git commit -m "giriş ekranı: PIN unutma ipucu"
```
