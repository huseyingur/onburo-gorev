'use client';
/* Eğitim bölüm düzenleyicisi (Yönetici ve Manager): bölüm başlığı, hedef süre, test soru sayısı, alt bölümler (ders blokları +
   sorular), taslağı kaydetme (iyimser kilit) ve yayınlama. Bilgi Merkezi düzenleyicisinin blok kartlarını ve fotoğraf yüklemesini
   kullanır (fotoğraflar egitim-foto deposuna gider). Asıl yetki ve yayın denetimi veritabanındadır (RLS, egitim_yayinla). */
import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { imagePaths, moveItem, newBlock } from '../lib/wiki/blocks';
import { tarih } from '../lib/wiki/date';
import { TASLAK_LIMITS, havuzSayisi, taslakAc, taslakKaydet, yayinHatalari, yayinla, yeniAltBolum, yeniSecenek, yeniSoru } from '../lib/egitim/taslak';
import { programAdi } from '../lib/egitim/ozet';
import { egitimHref } from '../lib/egitim/route';
import { useLoad, Loaded, PageHead } from './data';
import { Empty, Field, Msg, ask, errText, toast } from './ui';
import { DuzenliTekrarKarti } from './egitimtekraryonet';
import { useSignedUrls } from './wikiblocks';
import { BLOK_ADI, BlokKarti, EKLE, anahtarli, dolu, fotoYukle, sade } from './wikiedit';

const BUCKET = 'egitim-foto';
const CAKISMA = 'Bu taslak başka biri tarafından değiştirilmiş. Sayfayı yenileyip tekrar deneyin; yazdıklarınızı önce bir yere kopyalayın.';

/* Düzenleyicideki bloklar, sıra değişince metin kutuları karışmasın diye geçici bir anahtar (_k) taşır; kaydederken atılır. */
const forma = (b) => ({ ...b, subsections: (Array.isArray(b.subsections) ? b.subsections : []).map((s) => ({ ...s, blocks: (Array.isArray(s.blocks) ? s.blocks : []).map(anahtarli) })) });
const govde = (f) => ({ title: f.title, target_days: f.target_days, test_size: f.test_size, subsections: f.subsections.map((s) => ({ ...s, blocks: sade(s.blocks) })) });
const goruntu = (f) => JSON.stringify(govde(f));

/* Kaydedilmemiş düzenleme, başka sayfaya gidilirken ekran kapandığı için burada tutulur; "ayrılma" iptal edilirse geri yüklenir. */
let bekleyen = null;

const harf = (k) => String.fromCharCode(65 + k);
const soruDolu = (q) => !!q.text.trim() || q.options.some((o) => o.text.trim());

async function yukle(id) {
  const { data: bolum, error } = await supabase.from('egitim_sections').select('id, program_id, title, published_at, archived_at, repeat_months').eq('id', id).maybeSingle();
  if (error) throw error;
  if (!bolum) return null;
  if (bolum.archived_at) return { bolum, arsiv: true };
  const { data: program, error: e2 } = await supabase.from('egitim_programs').select('id, user_group, name').eq('id', bolum.program_id).maybeSingle();
  if (e2) throw e2;
  const { body, updatedAt } = await taslakAc({ db: supabase, sectionId: id });
  return { bolum, program, body, updatedAt };
}

function SoruKarti({ q, n, son, guncelle, tasi, sil }) {
  const secenekEkle = () => guncelle((x) => (x.options.length < TASLAK_LIMITS.secenek ? { ...x, options: [...x.options, yeniSecenek()] } : x));
  const secenekSil = (oid) => guncelle((x) => (x.options.length > 2 ? { ...x, options: x.options.filter((o) => o.id !== oid), correct: x.correct === oid ? null : x.correct } : x));
  const secenekYaz = (oid, text) => guncelle((x) => ({ ...x, options: x.options.map((o) => (o.id === oid ? { ...o, text } : o)) }));
  return (
    <li className="eg-soru">
      <div className="wk-blok-ust">
        <b>Soru {n}{q.test_only && <span className="badge"> Yalnızca testte</span>}</b>
        <div className="wk-blok-kon">
          <button type="button" className="btn ghost sm" aria-label={`${n}. soruyu yukarı taşı`} disabled={n === 1} onClick={() => tasi(-1)}>↑</button>
          <button type="button" className="btn ghost sm" aria-label={`${n}. soruyu aşağı taşı`} disabled={n === son} onClick={() => tasi(1)}>↓</button>
          <button type="button" className="btn danger sm" aria-label={`${n}. soruyu sil`} onClick={sil}>Sil</button>
        </div>
      </div>
      <textarea rows={2} aria-label={`${n}. soru metni`} placeholder="Soru metni" maxLength={TASLAK_LIMITS.soruMetni} value={q.text} onChange={(e) => guncelle((x) => ({ ...x, text: e.target.value }))} />
      <fieldset className="eg-secenekler">
        <legend className="sr">{n}. soru seçenekleri; doğru olanı işaretleyin</legend>
        {q.options.map((o, k) => (
          <div className="eg-secenek" key={o.id}>
            <input type="radio" name={`dogru-${q.id}`} checked={q.correct === o.id} onChange={() => guncelle((x) => ({ ...x, correct: o.id }))} aria-label={`${harf(k)} şıkkı doğru cevap`} />
            <input type="text" aria-label={`${n}. soru, ${harf(k)} şıkkı`} placeholder={`${harf(k)} şıkkı`} maxLength={TASLAK_LIMITS.secenekMetni} value={o.text} onChange={(e) => secenekYaz(o.id, e.target.value)} />
            <button type="button" className="btn ghost sm" aria-label={`${harf(k)} şıkkını sil`} disabled={q.options.length <= 2} onClick={() => secenekSil(o.id)}>Sil</button>
          </div>
        ))}
      </fieldset>
      <p className="hint">Doğru şıkkın yanındaki daireyi işaretleyin. 2 ile 5 şık olmalı.</p>
      <div className="eg-soru-alt">
        <button type="button" className="btn ghost sm" disabled={q.options.length >= TASLAK_LIMITS.secenek} onClick={secenekEkle}>+ Şık ekle</button>
        <label className="eg-onay"><input type="checkbox" checked={q.test_only} onChange={(e) => guncelle((x) => ({ ...x, test_only: e.target.checked }))} /> Yalnızca testte kullan</label>
      </div>
    </li>
  );
}

function Duzenleyici({ c, veri }) {
  const { bolum, program } = veri;
  const id = bolum.id;
  const adres = egitimHref.duzenle(id);
  const geri = egitimHref.program(bolum.program_id);
  const [bas] = useState(() => {
    if (bekleyen && bekleyen.id === id) return bekleyen;
    const f = forma(veri.body);
    return { form: f, updatedAt: veri.updatedAt, kayitli: goruntu(f), acik: f.subsections.length ? [f.subsections[0].id] : [] };
  });
  const [form, setForm] = useState(bas.form);
  const [updatedAt, setUpdatedAt] = useState(bas.updatedAt); // metin kalır: Date'e çevrilirse mikrosaniye kaybolur ve damga eşleşmez
  const [kayitli, setKayitli] = useState(bas.kayitli);
  const [acik, setAcik] = useState(() => new Set(bas.acik));
  const [hata, setHata] = useState('');
  const [busy, setBusy] = useState('');
  const [aralikAy, setAralikAy] = useState(bolum.repeat_months === undefined ? null : bolum.repeat_months); // kayıtlı tekrar aralığı (düzenli eğitim; taslaktan bağımsız)
  const [foto, setFoto] = useState(false);
  const [eksikGoster, setEksikGoster] = useState(false);
  const dosya = useRef(null);
  const fotoHedef = useRef(null);
  const izin = useRef(false); // bilerek ayrılırken (Vazgeç, yayın) uyarı sorulmaz
  const kirli = goruntu(form) !== kayitli;
  const son = useRef({});
  useLayoutEffect(() => { son.current = { form, updatedAt, kayitli, kirli, acik }; });
  const tumBloklar = form.subsections.flatMap((s) => s.blocks);
  const urls = useSignedUrls(imagePaths(tumBloklar), BUCKET);
  const eksikler = eksikGoster ? yayinHatalari(govde(form)) : [];

  useEffect(() => { bekleyen = null; }, []);

  /* Kaydedilmemiş değişiklikle ayrılma: yenileme / sekme kapama için beforeunload; menü ve geri tuşu için popstate + hashchange
     (Bilgi Merkezi düzenleyicisindeki düzenek; ayrıntılı açıklama orada). */
  useEffect(() => {
    let sorulan = '';
    const oncesi = (e) => { if (son.current.kirli && !izin.current) { e.preventDefault(); e.returnValue = ''; } };
    const degisti = () => {
      const s = son.current;
      const hash = window.location.hash;
      if (!s.kirli || izin.current || hash.toLowerCase() === adres || hash === sorulan) return;
      sorulan = hash;
      bekleyen = { id, form: s.form, updatedAt: s.updatedAt, kayitli: s.kayitli, acik: [...s.acik] };
      ask({ title: 'Kaydedilmemiş değişiklikler var', body: 'Bu sayfadan ayrılırsanız yazdıklarınız kaybolur.', confirm: 'Kaydetmeden ayrıl', cancel: 'Düzenlemeye dön', danger: true })
        .then((ayril) => { sorulan = ''; if (ayril) bekleyen = null; else window.location.hash = adres; });
    };
    window.addEventListener('beforeunload', oncesi);
    window.addEventListener('popstate', degisti, true);
    window.addEventListener('hashchange', degisti, true);
    return () => {
      window.removeEventListener('beforeunload', oncesi);
      window.removeEventListener('popstate', degisti, true);
      window.removeEventListener('hashchange', degisti, true);
    };
  }, [id, adres]);

  const alan = (patch) => setForm((f) => ({ ...f, ...patch }));
  const sayi = (v) => (v === '' ? '' : Number(v));
  const altGuncelle = (aid, fn) => setForm((f) => ({ ...f, subsections: f.subsections.map((s) => (s.id === aid ? fn(s) : s)) }));
  const ac = (aid, durum) => setAcik((a) => { const y = new Set(a); if (durum) y.add(aid); else y.delete(aid); return y; });

  function altEkle() {
    if (form.subsections.length >= TASLAK_LIMITS.altBolum) { setHata(`En çok ${TASLAK_LIMITS.altBolum} alt bölüm olabilir.`); return; }
    const a = yeniAltBolum();
    setForm((f) => ({ ...f, subsections: [...f.subsections, a] }));
    ac(a.id, true);
  }
  const altTasi = (i, yon) => setForm((f) => ({ ...f, subsections: moveItem(f.subsections, i, yon) }));
  async function altSil(i) {
    const a = form.subsections[i];
    if ((a.blocks.some(dolu) || a.questions.some(soruDolu) || a.title.trim())
      && !(await ask({ title: `${i + 1}. alt bölüm silinsin mi?`, body: 'Dersi ve soruları kaybolur. Bölümü yayınlamadan önce vazgeçerseniz yayındaki hali etkilenmez.', confirm: 'Sil', danger: true }))) return;
    setForm((f) => ({ ...f, subsections: f.subsections.filter((x) => x.id !== a.id) }));
  }

  const blokEkle = (aid, blok) => altGuncelle(aid, (s) => ({ ...s, blocks: [...s.blocks, anahtarli(blok)] }));
  const blokDegistir = (aid, i, patch) => altGuncelle(aid, (s) => ({ ...s, blocks: s.blocks.map((b, j) => (j === i ? { ...b, ...patch } : b)) }));
  const blokTasi = (aid, i, yon) => altGuncelle(aid, (s) => ({ ...s, blocks: moveItem(s.blocks, i, yon) }));
  async function blokSil(aid, i) {
    const b = form.subsections.find((s) => s.id === aid).blocks[i];
    if (dolu(b) && !(await ask({ title: `${i + 1}. blok silinsin mi?`, body: 'Bu blokta yazılanlar kaybolur.', confirm: 'Sil', danger: true }))) return;
    altGuncelle(aid, (s) => ({ ...s, blocks: s.blocks.filter((x) => x._k !== b._k) }));
  }

  function soruEkle(aid) {
    const a = form.subsections.find((s) => s.id === aid);
    if (a.questions.length >= TASLAK_LIMITS.soru) { setHata(`Bir alt bölümde en çok ${TASLAK_LIMITS.soru} soru olabilir.`); return; }
    altGuncelle(aid, (s) => ({ ...s, questions: [...s.questions, yeniSoru()] }));
  }
  const soruGuncelle = (aid, qid, fn) => altGuncelle(aid, (s) => ({ ...s, questions: s.questions.map((q) => (q.id === qid ? fn(q) : q)) }));
  const soruTasi = (aid, i, yon) => altGuncelle(aid, (s) => ({ ...s, questions: moveItem(s.questions, i, yon) }));
  async function soruSil(aid, qid) {
    const q = form.subsections.find((s) => s.id === aid).questions.find((x) => x.id === qid);
    if (soruDolu(q) && !(await ask({ title: 'Soru silinsin mi?', body: 'Sorunun metni ve şıkları kaybolur.', confirm: 'Sil', danger: true }))) return;
    altGuncelle(aid, (s) => ({ ...s, questions: s.questions.filter((x) => x.id !== qid) }));
  }

  function fotoSec(aid) {
    fotoHedef.current = aid;
    if (dosya.current) dosya.current.click();
  }
  async function fotoEkle(file) {
    const aid = fotoHedef.current;
    if (!file || !aid) return;
    setHata('');
    setFoto(true);
    try {
      blokEkle(aid, { type: 'image', path: await fotoYukle(file, BUCKET), caption: '' });
    } catch (e) { setHata(errText(e)); } finally { setFoto(false); }
  }

  // Başarıda yeni damgayı, olmazsa null döner (iletiyi kendisi gösterir).
  async function kaydet() {
    setHata('');
    const f = son.current.form;
    try {
      const damga = await taslakKaydet({ db: supabase, sectionId: id, body: govde(f), expectedUpdatedAt: son.current.updatedAt });
      setUpdatedAt(damga);
      setKayitli(goruntu(f));
      return damga;
    } catch (e) {
      setHata(e && e.code === 'conflict' ? CAKISMA : e && e.code === 'invalid' ? e.message : errText(e));
      return null;
    }
  }

  async function kaydetDugmesi() {
    if (busy) return;
    setBusy('kaydet');
    try { if (await kaydet()) toast('Taslak kaydedildi'); } finally { setBusy(''); }
  }

  async function yayinlaDugmesi() {
    if (busy) return;
    setHata('');
    setEksikGoster(true);
    if (yayinHatalari(govde(form)).length) { setHata('Yayınlamadan önce aşağıdaki eksikleri tamamlayın.'); return; }
    setBusy('yayinla');
    try {
      let damga = updatedAt;
      if (kirli) { damga = await kaydet(); if (!damga) return; }
      if (!(await ask({ title: 'Yayınlansın mı?', body: 'Yayındaki içeriğin yerini alır. Bölüm personele atandığında bu hali görünür.', confirm: 'Yayınla' }))) return;
      const s = await yayinla({ db: supabase, sectionId: id, expectedUpdatedAt: damga });
      if (!s.ok) { setHata(errText(s.error)); return; }
      izin.current = true;
      bekleyen = null;
      c.bump();
      toast('Yayınlandı');
      window.location.hash = geri;
    } finally { setBusy(''); }
  }

  async function vazgec() {
    if (busy) return;
    if (kirli && !(await ask({ title: 'Değişiklikler atılsın mı?', body: 'Kaydedilmemiş değişiklikler kaybolur. Daha önce kaydettiğiniz taslak silinmez.', confirm: 'Değişiklikleri at', cancel: 'Düzenlemeye dön', danger: true }))) return;
    izin.current = true;
    window.location.hash = geri;
  }

  const durum = bolum.published_at ? `Yayında · son yayın: ${tarih(bolum.published_at)}` : 'Yayında değil';
  const mesgul = !!busy || foto;
  const havuz = havuzSayisi(form);
  return (
    <div className="wk-ed eg-ed">
      <a className="wk-back" href={geri}>← {program ? programAdi(program) : 'Program'}</a>
      <PageHead page="egitim" title="Bölümü düzenle" sub={`${durum}${kirli ? ' · Kaydedilmemiş değişiklik var' : ''}`}>
        <button type="button" className="btn ghost" disabled={!!busy} onClick={vazgec}>Vazgeç</button>
        <button type="button" className="btn ghost" disabled={mesgul} onClick={kaydetDugmesi}>{busy === 'kaydet' ? 'Kaydediliyor…' : 'Taslak kaydet'}</button>
        <button type="button" className="btn" disabled={mesgul} onClick={yayinlaDugmesi}>{busy === 'yayinla' ? 'Yayınlanıyor…' : 'Yayınla'}</button>
      </PageHead>
      <Msg>{hata}</Msg>
      {eksikGoster && (eksikler.length > 0
        ? <div className="notice is-warn" role="status"><b>Yayınlamak için eksikler ({eksikler.length})</b><ul className="eg-eksik">{eksikler.map((e, i) => <li key={i}>{e}</li>)}</ul></div>
        : <div className="ok-msg" role="status">Eksik yok; yayınlayabilirsiniz.</div>)}
      <div className="wk-ed-alanlar">
        <Field label="Bölüm başlığı" required>
          <input type="text" maxLength={TASLAK_LIMITS.baslik} value={form.title} onChange={(e) => alan({ title: e.target.value })} />
        </Field>
        <Field label="Hedef süre (gün)" hint="Bölüm açıldığı günden itibaren takvim günü; geciken personel raporda görünür." required>
          <input type="number" inputMode="numeric" min={TASLAK_LIMITS.hedefGunEnAz} max={TASLAK_LIMITS.hedefGunEnCok} value={form.target_days} onChange={(e) => alan({ target_days: sayi(e.target.value) })} />
        </Field>
        <Field label="Bölüm testindeki soru sayısı" hint={`Soru havuzu: ${havuz}. Havuz bu sayıdan küçükse yayınlanamaz.`} required>
          <select value={form.test_size} onChange={(e) => alan({ test_size: Number(e.target.value) })}>
            {Array.from({ length: TASLAK_LIMITS.testEnCok - TASLAK_LIMITS.testEnAz + 1 }, (_, k) => TASLAK_LIMITS.testEnAz + k).map((n) => <option key={n} value={n}>{n}</option>)}
          </select>
        </Field>
      </div>

      <DuzenliTekrarKarti bolumId={id} aralikAy={aralikAy} yayinda={!!bolum.published_at} onDegisti={setAralikAy} people={c.people} />

      <h2 className="eg-h">Alt bölümler</h2>
      {form.subsections.length === 0
        ? <p className="wk-yok">Henüz alt bölüm yok. Aşağıdan ekleyin.</p>
        : (
          <ol className="eg-altlar">
            {form.subsections.map((s, i) => {
              const normal = s.questions.filter((q) => !q.test_only).length;
              const acikMi = acik.has(s.id);
              return (
                <li key={s.id} className="eg-alt">
                  <div className="eg-alt-ust">
                    <button type="button" className="eg-alt-baslik" aria-expanded={acikMi} onClick={() => ac(s.id, !acikMi)}>
                      <b>{i + 1}. {s.title.trim() || 'Başlıksız alt bölüm'}</b>
                      <span className="meta">{s.blocks.length} blok · {s.questions.length} soru</span>
                    </button>
                    <div className="wk-blok-kon">
                      <button type="button" className="btn ghost sm" aria-label={`${i + 1}. alt bölümü yukarı taşı`} disabled={i === 0} onClick={() => altTasi(i, -1)}>↑</button>
                      <button type="button" className="btn ghost sm" aria-label={`${i + 1}. alt bölümü aşağı taşı`} disabled={i === form.subsections.length - 1} onClick={() => altTasi(i, 1)}>↓</button>
                      <button type="button" className="btn danger sm" aria-label={`${i + 1}. alt bölümü sil`} onClick={() => altSil(i)}>Sil</button>
                    </div>
                  </div>
                  {acikMi && (
                    <div className="eg-alt-govde">
                      <Field label="Alt bölüm başlığı" required>
                        <input type="text" maxLength={TASLAK_LIMITS.baslik} value={s.title} onChange={(e) => altGuncelle(s.id, (x) => ({ ...x, title: e.target.value }))} />
                      </Field>
                      <h3 className="eg-h">Ders</h3>
                      <p className="hint">Metin, fotoğraf ve isteğe bağlı video bağlantısı. En az bir metin veya adımlar bloğu gerekir.</p>
                      {s.blocks.length === 0
                        ? <p className="wk-yok">Henüz blok yok. Aşağıdan ekleyin.</p>
                        : (
                          <ol className="wk-bloklar">
                            {s.blocks.map((b, j) => <BlokKarti key={b._k} blok={b} i={j} son={s.blocks.length - 1} urls={urls}
                              degistir={(k, patch) => blokDegistir(s.id, k, patch)} tasi={(k, yon) => blokTasi(s.id, k, yon)} sil={(k) => blokSil(s.id, k)} />)}
                          </ol>
                        )}
                      <div className="wk-ekle" role="group" aria-label="Blok ekle">
                        <span className="meta">Ekle:</span>
                        {EKLE.map((t) => (t === 'image'
                          ? <button key={t} type="button" className="btn ghost sm" disabled={mesgul} onClick={() => fotoSec(s.id)}>{foto ? 'Yükleniyor…' : '+ Fotoğraf'}</button>
                          : <button key={t} type="button" className="btn ghost sm" onClick={() => blokEkle(s.id, newBlock(t))}>+ {BLOK_ADI[t]}</button>))}
                      </div>
                      <h3 className="eg-h">Sorular</h3>
                      <p className="hint">Dersin sonunda 3 ile 5 soru sorulur (şu an {normal}). "Yalnızca testte kullan" işaretli sorular ders sonunda sorulmaz, yalnızca bölüm testinde çıkar.</p>
                      {s.questions.length === 0
                        ? <p className="wk-yok">Henüz soru yok.</p>
                        : (
                          <ol className="eg-sorular">
                            {s.questions.map((q, j) => <SoruKarti key={q.id} q={q} n={j + 1} son={s.questions.length}
                              guncelle={(fn) => soruGuncelle(s.id, q.id, fn)} tasi={(yon) => soruTasi(s.id, j, yon)} sil={() => soruSil(s.id, q.id)} />)}
                          </ol>
                        )}
                      <button type="button" className="btn ghost sm" onClick={() => soruEkle(s.id)}>+ Soru ekle</button>
                    </div>
                  )}
                </li>
              );
            })}
          </ol>
        )}
      <div className="wk-ekle">
        <button type="button" className="btn ghost" onClick={altEkle}>+ Alt bölüm ekle</button>
      </div>
      <input ref={dosya} type="file" accept="image/*" hidden onChange={(e) => { const d = e.target.files && e.target.files[0]; e.target.value = ''; fotoEkle(d); }} />
    </div>
  );
}

export default function EgitimEdit({ c, id }) {
  const s = useLoad(() => yukle(id), 0, [id], null); // sürüm sabit: canlı güncellemeler yazılanları ezmesin
  return (
    <>
      {s.loading && <PageHead page="egitim" />}
      <Loaded s={s}>
        {!s.data && (
          <>
            <PageHead page="egitim" />
            <Empty title="Bölüm bulunamadı" action={<a className="btn" href={egitimHref.programlar}>Programlar</a>}>Başka biri arşive almış olabilir.</Empty>
          </>
        )}
        {s.data && s.data.arsiv && (
          <>
            <PageHead page="egitim" />
            <Empty title="Bölüm arşivde" action={<a className="btn" href={egitimHref.programlar}>Programlar</a>}>Arşivdeki bölüm düzenlenemez.</Empty>
          </>
        )}
        {s.data && !s.data.arsiv && <Duzenleyici key={id} c={c} veri={s.data} />}
      </Loaded>
    </>
  );
}
