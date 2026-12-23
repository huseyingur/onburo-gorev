'use client';
/* Eğitim programları (Yönetici ve Manager): pozisyon listesi, program ağacı (bölümler), kopyalama, arşiv ve yedek.
   Asıl yetki veritabanındadır (RLS ve işlevler); bu ekran yalnızca c.isAdmin için açılır. İçerik düzenleyicisi egitimedit.js'tedir. */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { moveItem } from '../lib/wiki/blocks';
import { EGITIM_GRUPLARI, TASLAK_LIMITS, bolumArsivle, bolumOlustur, bolumSirala, kopyala, programArsivle, programOlustur } from '../lib/egitim/taslak';
import { DURUM_ADI, bolumOzeti, programAdi } from '../lib/egitim/ozet';
import { egitimHref } from '../lib/egitim/route';
import { useLoad, Loaded, PageHead, fetchAll } from './data';
import { Empty, Field, Menu, Modal, ask, errText, toast, useModalClean } from './ui';
import { egitimYedekIndir } from './egitimbackup';

const BOS = { programs: [], sections: [], subsections: [], questions: [], drafts: [] };
const yukle = async () => {
  const [programs, sections, subsections, questions, drafts] = await Promise.all([
    fetchAll(() => supabase.from('egitim_programs').select('id, user_group, name, created_at').is('archived_at', null)),
    fetchAll(() => supabase.from('egitim_sections').select('id, program_id, title, sort_order, target_days, test_size, published_at').is('archived_at', null)),
    fetchAll(() => supabase.from('egitim_subsections').select('id, section_id').is('archived_at', null)),
    fetchAll(() => supabase.from('egitim_questions').select('id, subsection_id').is('archived_at', null)),
    fetchAll(() => supabase.from('egitim_drafts').select('section_id, updated_at, body')),
  ]);
  return { programs, sections, subsections, questions, drafts };
};

const git = (adres) => { window.location.hash = adres; };
const ROZET = { taslak: 'is-new', yayinda: 'is-ok', degisiklik: 'is-late' };
// İşlev sarmalayıcıları { ok, error } döner; hatayı fırlatıp ortak hata gösterimine bırakır
const tamam = (r) => { if (!r.ok) throw r.error; return r; };

function Satir({ baslik, rozetler, meta, href, menu, eylem }) {
  const icerik = (
    <>
      <b>{baslik}</b>
      <span className="wk-arow-alt">{rozetler}<span className="meta">{meta}</span></span>
    </>
  );
  return (
    <div className="wk-arow">
      {href ? <a className="wk-arow-ana" href={href}>{icerik}</a> : <div className="wk-arow-ana">{icerik}</div>}
      {eylem}
      <Menu label={`${baslik} işlemleri`} items={menu} />
    </div>
  );
}

function KopyaForm({ kaynak, hedefler, onKopyala, onClose, busy }) {
  const clean = useModalClean();
  const ilk = hedefler.find((h) => !h.dolu);
  const [hedef, setHedef] = useState(ilk ? ilk.key : '');
  return (
    <form onSubmit={(e) => { e.preventDefault(); if (hedef) onKopyala(hedef); }}>
      <p className="dialog-text">
        "{kaynak}" programının yalnızca yayınlanmış bölümleri seçilen pozisyona taslak olarak kopyalanır; yayınlanmaz.
        Fotoğraflar aynı dosyayı paylaşır. Hedef pozisyonda bölüm varsa üzerine yazılmaz.
      </p>
      <Field label="Hedef pozisyon" required>
        <select value={hedef} onChange={(e) => { setHedef(e.target.value); clean(); }} data-autofocus>
          {!ilk && <option value="">Boş pozisyon yok</option>}
          {hedefler.map((h) => <option key={h.key} value={h.key} disabled={h.dolu}>{h.label}{h.dolu ? ' (içeriği var)' : ''}</option>)}
        </select>
      </Field>
      <div className="actions">
        <button className="btn" disabled={busy || !hedef}>{busy ? 'Kopyalanıyor…' : 'Kopyala'}</button>
        <button type="button" className="btn ghost" onClick={onClose}>Vazgeç</button>
      </div>
    </form>
  );
}

export function EgitimAdmin({ c, programId }) {
  const [sayac, setSayac] = useState(0);
  const s = useLoad(yukle, sayac, [], BOS); // sürüm yerel: başka ekranların canlı güncellemeleri listeyi gereksiz yenilemesin
  const [busy, setBusy] = useState(false);
  const [yedekte, setYedekte] = useState(false);
  const [kopya, setKopya] = useState(null); // kopyalanacak programın pozisyon anahtarı
  const { programs, sections, subsections, questions, drafts } = s.data;

  // Her işlem: tekrar tıklamayı engelle, hatayı göster, sonunda (hata olsa da) listeyi yenile.
  // İşlem false döndürürse (onay penceresinde vazgeçildi) "bitti" bildirimi gösterilmez.
  async function calistir(is, bitti) {
    if (busy) return;
    setBusy(true);
    try { const r = await is(); if (bitti && r !== false) toast(bitti); } catch (e) { toast(errText(e), { error: true }); } finally { setBusy(false); setSayac((n) => n + 1); }
  }
  async function yedekAl() {
    if (yedekte) return;
    setYedekte(true);
    try {
      const r = await egitimYedekIndir();
      toast(`Yedek indirildi: ${r.program} program, ${r.bolum} bölüm, ${r.soru} soru, ${r.taslak} taslak, ${r.foto} fotoğraf.`);
    } catch (e) { toast(errText(e), { error: true }); } finally { setYedekte(false); }
  }

  const bolumlerOf = (p) => sections.filter((x) => x.program_id === p.id).sort((a, b) => (a.sort_order - b.sort_order) || String(a.title).localeCompare(String(b.title), 'tr'));
  const taslakOf = new Map(drafts.map((d) => [d.section_id, d]));
  const canliHavuz = (sec) => {
    const altlar = new Set(subsections.filter((x) => x.section_id === sec.id).map((x) => x.id));
    return questions.filter((q) => altlar.has(q.subsection_id)).length;
  };
  const ozet = (sec) => bolumOzeti(sec, taslakOf.get(sec.id), canliHavuz(sec));

  const programOlusturAc = (g) => calistir(async () => {
    const r = tamam(await programOlustur({ db: supabase, group: g.key }));
    git(egitimHref.program(r.id));
  });
  const programKapat = (p) => calistir(async () => {
    const onay = await ask({
      title: 'Program arşive alınsın mı?',
      body: `"${programAdi(p)}" ve tüm bölümleri arşive alınır; personele görünmez olur. Geri alınamaz. İçerik yedekte durur ("Dışa aktar (yedek)" ile indirebilirsiniz).`,
      confirm: 'Arşive al', danger: true,
    });
    if (!onay) return false;
    tamam(await programArsivle({ db: supabase, programId: p.id }));
    git(egitimHref.programlar);
  }, 'Program arşive alındı');
  const kopyalaCalistir = (hedef) => calistir(async () => {
    const r = tamam(await kopyala({ db: supabase, fromGroup: kopya, toGroup: hedef }));
    setKopya(null);
    git(egitimHref.program(r.programId));
  }, 'Kopyalandı: bölümler taslak olarak eklendi, yayınlanmadı.');
  const bolumEkle = (p) => calistir(async () => {
    const ad = await ask({ title: 'Yeni bölüm', label: 'Bölüm adı', input: '', confirm: 'Ekle' });
    if (!ad) return;
    if (Array.from(ad).length > TASLAK_LIMITS.baslik) throw new Error(`Bölüm adı en çok ${TASLAK_LIMITS.baslik} karakter olabilir.`);
    const r = tamam(await bolumOlustur({ db: supabase, programId: p.id, title: ad }));
    git(egitimHref.duzenle(r.id));
  });
  const bolumTasi = (p, sec, yon) => calistir(async () => {
    const idler = bolumlerOf(p).map((x) => x.id);
    const yeni = moveItem(idler, idler.indexOf(sec.id), yon);
    tamam(await bolumSirala({ db: supabase, programId: p.id, order: yeni }));
  });
  const bolumKapat = (sec, baslik) => calistir(async () => {
    const onay = await ask({
      title: 'Bölüm arşive alınsın mı?',
      body: `"${baslik}" ve dersleri, soruları arşive alınır; personele görünmez olur. Geri alınamaz. İçerik yedekte durur.`,
      confirm: 'Arşive al', danger: true,
    });
    if (!onay) return false;
    tamam(await bolumArsivle({ db: supabase, sectionId: sec.id }));
  }, 'Bölüm arşive alındı');

  const yedekDugmesi = <button type="button" className="btn ghost" disabled={busy || yedekte} onClick={yedekAl}>{yedekte ? 'Hazırlanıyor…' : 'Dışa aktar (yedek)'}</button>;

  const kopyaPenceresi = kopya && (() => {
    const kaynakProgram = programs.find((p) => p.user_group === kopya);
    const hedefler = EGITIM_GRUPLARI.filter((g) => g.key !== kopya).map((g) => {
      const p = programs.find((x) => x.user_group === g.key);
      return { ...g, dolu: !!p && sections.some((x) => x.program_id === p.id) };
    });
    return (
      <Modal title="Başka pozisyona kopyala" subtitle={kaynakProgram ? programAdi(kaynakProgram) : undefined} onClose={() => setKopya(null)} size="sm">
        <KopyaForm kaynak={kaynakProgram ? programAdi(kaynakProgram) : ''} hedefler={hedefler} busy={busy} onKopyala={kopyalaCalistir} onClose={() => setKopya(null)} />
      </Modal>
    );
  })();

  // ---- Program ağacı ----
  if (programId) {
    const p = programs.find((x) => x.id === programId);
    const liste = p ? bolumlerOf(p) : [];
    return (
      <>
        <a className="wk-back" href={egitimHref.programlar}>← Programlar</a>
        <PageHead page="egitim" title={p ? programAdi(p) : 'Program'} sub="Bölümler sırayla açılır; bir bölüm bitmeden sonrakine geçilmez">
          {p && yedekDugmesi}
          {p && <button type="button" className="btn" disabled={busy} onClick={() => bolumEkle(p)}>Bölüm ekle</button>}
          {p && <Menu label="Program işlemleri" items={[
            { label: 'Başka pozisyona kopyala', onClick: () => setKopya(p.user_group) },
            { label: 'Programı arşive al', danger: true, onClick: () => programKapat(p) },
          ]} />}
        </PageHead>
        <Loaded s={s}>
          {!p && <Empty title="Program bulunamadı" action={<a className="btn" href={egitimHref.programlar}>Programlar</a>}>Arşive alınmış veya silinmiş olabilir.</Empty>}
          {p && !liste.length && <Empty title="Henüz bölüm yok">"Bölüm ekle" ile ilk bölümü açın.</Empty>}
          {p && liste.map((sec, i) => {
            const o = ozet(sec);
            return (
              <Satir key={sec.id} baslik={`${i + 1}. ${o.baslik}`} href={egitimHref.duzenle(sec.id)}
                rozetler={<><span className={`badge ${ROZET[o.durum]}`}>{DURUM_ADI[o.durum]}</span>{o.uyari && <span className="badge is-late">{o.uyari}</span>}</>}
                meta={`${o.hedefGun} gün · test ${o.testSoru} soru · havuz ${o.havuz}`}
                menu={[
                  { label: 'Düzenle', onClick: () => git(egitimHref.duzenle(sec.id)) },
                  i > 0 && { label: 'Yukarı taşı', onClick: () => bolumTasi(p, sec, -1) },
                  i < liste.length - 1 && { label: 'Aşağı taşı', onClick: () => bolumTasi(p, sec, 1) },
                  { label: 'Arşive al', danger: true, onClick: () => bolumKapat(sec, o.baslik) },
                ]} />
            );
          })}
          {p && <p className="meta">Bu sürümde yalnızca içerik yazılır; bölümlerin personele atanması sonraki aşamadadır.</p>}
        </Loaded>
        {kopyaPenceresi}
      </>
    );
  }

  // ---- Pozisyon listesi ----
  return (
    <>
      <PageHead page="egitim" sub="Her pozisyonun eğitim programı ayrıdır">{yedekDugmesi}</PageHead>
      <Loaded s={s}>
        <section className="wk-grup">
          {EGITIM_GRUPLARI.map((g) => {
            const p = programs.find((x) => x.user_group === g.key);
            const liste = p ? bolumlerOf(p) : [];
            const yayinda = liste.filter((x) => x.published_at).length;
            return (
              <Satir key={g.key} baslik={g.label}
                href={p ? egitimHref.program(p.id) : undefined}
                rozetler={p ? <span className={`badge ${liste.length ? 'is-ok' : 'is-new'}`}>{liste.length ? 'Program var' : 'Boş program'}</span> : <span className="badge">Program yok</span>}
                meta={p ? `${liste.length} bölüm · ${yayinda} yayında` : 'Henüz oluşturulmadı'}
                eylem={p ? undefined : <button type="button" className="btn sm" disabled={busy} onClick={() => programOlusturAc(g)}>Program oluştur</button>}
                menu={p
                  ? [
                    { label: 'Aç', onClick: () => git(egitimHref.program(p.id)) },
                    { label: 'Başka pozisyona kopyala', onClick: () => setKopya(g.key) },
                    { label: 'Programı arşive al', danger: true, onClick: () => programKapat(p) },
                  ]
                  : []} />
            );
          })}
        </section>
        <p className="meta">Yönetici, Manager, Trainee, GR ve Kort için program yoktur.</p>
      </Loaded>
      {kopyaPenceresi}
    </>
  );
}
