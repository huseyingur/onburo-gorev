'use client';
/* Eğitim: atama ekranı (Yönetici ve Manager). Kişiye ata, bir pozisyonun tümüne ata, mentor değiştir, atamayı kapat.
   Program kişinin pozisyonundan gelir. Asıl yetki ve kurallar veritabanındaki işlevlerdedir (egitim_ata, egitim_toplu_ata,
   egitim_atama_degistir, egitim_atama_kapat); buradaki süzme yalnızca seçim listelerini makul tutar. */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { ata, atamaDegistir, atamaKapat, rpcHata, topluAta } from '../lib/egitim/api';
import { atamaSatiri, atanabilirKisiler, mentorAdaylari, programDurumu, topluOnizleme, topluSonuc } from '../lib/egitim/atama';
import { EGITIM_GRUPLARI } from '../lib/egitim/taslak';
import { fmtD, todayStr } from '../lib/util';
import { PageHead, useLoad, Loaded, fetchAll } from './data';
import { DateInput, Empty, Field, Modal, Segmented, ask, toast, useModalClean } from './ui';
import { Satir } from './egitimadmin';

const BOS = { atamalar: [], programs: [], sections: [] };
const yukle = async () => {
  const [atamalar, programs, sections] = await Promise.all([
    fetchAll(() => supabase.from('egitim_assignments').select('id, profile_id, program_id, mentor_id, backup_mentor_id, start_date, closed_at, closed_reason').eq('kind', 'program')),
    fetchAll(() => supabase.from('egitim_programs').select('id, user_group, name, archived_at')),
    fetchAll(() => supabase.from('egitim_sections').select('id, program_id, sort_order, published_at').is('archived_at', null)),
  ]);
  return { atamalar, programs, sections };
};

const secenek = (k) => <option key={k.id} value={k.id}>{k.ad} · {k.grupAdi}</option>;

// Mentor ve yedek mentor seçimi (atama formu ve mentor değiştirme penceresi ortak kullanır)
function MentorSecimi({ people, kisiId, mentor, setMentor, yedek, setYedek }) {
  const mentorlar = mentorAdaylari(people, { haric: [kisiId] });
  const yedekler = mentorAdaylari(people, { haric: [kisiId, mentor] });
  return (
    <>
      <Field label="Mentor" optional hint="Mentor yoksa bölüm onaylarını Yönetici ve Manager verir.">
        <select value={mentor} onChange={(e) => { const v = e.target.value; setMentor(v); if (!v || v === yedek) setYedek(''); }}>
          <option value="">Mentor yok</option>
          {mentorlar.map(secenek)}
        </select>
      </Field>
      <Field label="Yedek mentor" optional hint="Asıl mentorun yerine onay verebilir.">
        <select value={yedek} disabled={!mentor} onChange={(e) => setYedek(e.target.value)}>
          <option value="">Yedek mentor yok</option>
          {yedekler.map(secenek)}
        </select>
      </Field>
    </>
  );
}

function AtamaFormu({ kisiler, people, programs, sections, onAta, onClose, busy }) {
  const [kisi, setKisi] = useState('');
  const [start, setStart] = useState(todayStr());
  const [mentor, setMentor] = useState('');
  const [yedek, setYedek] = useState('');
  const sec = kisiler.find((k) => k.id === kisi);
  const prog = sec ? programDurumu(sec.grup, programs, sections) : null;
  const gonderilebilir = !!sec && !!start && !!prog && prog.hazir;
  return (
    <form onSubmit={(e) => { e.preventDefault(); if (gonderilebilir) onAta({ profileId: kisi, start, mentorId: mentor || null, backupId: mentor ? (yedek || null) : null }); }}>
      <Field label="Kişi" required hint="Yalnızca eğitim programı olan pozisyonlardan, açık ataması olmayan aktif kişiler listelenir.">
        <select value={kisi} onChange={(e) => { const v = e.target.value; setKisi(v); setMentor((m) => (m === v ? '' : m)); setYedek((y) => (y === v ? '' : y)); }} data-autofocus>
          <option value="">Kişi seçin</option>
          {kisiler.map(secenek)}
        </select>
      </Field>
      {prog && (prog.hazir
        ? <p className="meta eg-program-satiri">Program: <b>{prog.ad}</b></p>
        : <div className="notice is-warn" role="alert">{prog.neden}</div>)}
      <Field label="Başlangıç tarihi" required hint="İlk bölüm bu günün başında açılır; hedef tarih buna göre hesaplanır.">
        <DateInput value={start} min={todayStr()} onChange={(e) => setStart(e.target.value)} />
      </Field>
      <MentorSecimi people={people} kisiId={kisi} mentor={mentor} setMentor={setMentor} yedek={yedek} setYedek={setYedek} />
      <div className="actions">
        <button className="btn" disabled={busy || !gonderilebilir}>{busy ? 'Atanıyor…' : 'Ata'}</button>
        <button type="button" className="btn ghost" onClick={onClose}>Vazgeç</button>
      </div>
    </form>
  );
}

function MentorDegistirFormu({ satir, people, onKaydet, onClose, busy }) {
  const [mentor, setMentor] = useState(satir.mentorId || '');
  const [yedek, setYedek] = useState(satir.yedekId || '');
  const mentorlar = mentorAdaylari(people, { haric: [satir.kisiId] });
  // Eski mentor artık aday değilse (pasif, grubu değişti) seçimde görünmez; kayıtta mentor boş olur
  const gecerli = (id) => (id && mentorlar.some((m) => m.id === id) ? id : '');
  const m = gecerli(mentor);
  const y = m ? gecerli(yedek) : '';
  return (
    <form onSubmit={(e) => { e.preventDefault(); onKaydet({ mentorId: m || null, backupId: y || null }); }}>
      <MentorSecimi people={people} kisiId={satir.kisiId} mentor={m} setMentor={setMentor} yedek={y} setYedek={setYedek} />
      <div className="actions">
        <button className="btn" disabled={busy}>{busy ? 'Kaydediliyor…' : 'Kaydet'}</button>
        <button type="button" className="btn ghost" onClick={onClose}>Vazgeç</button>
      </div>
    </form>
  );
}

function TopluFormu({ people, atamalar, programs, sections, onAta, onClose, busy }) {
  const clean = useModalClean();
  const [grup, setGrup] = useState('');
  const prog = grup ? programDurumu(grup, programs, sections) : null;
  const on = grup ? topluOnizleme(people, atamalar, grup) : null;
  const gonderilebilir = !!grup && !!prog && prog.hazir && on.atanacak > 0;
  const [start, setStart] = useState(todayStr());
  return (
    <form onSubmit={(e) => { e.preventDefault(); if (gonderilebilir && start) onAta({ group: grup, start, atanacak: on.atanacak }); }}>
      <p className="dialog-text">
        Seçilen pozisyondaki aktif ve açık ataması olmayan herkese programı mentorsuz atar. Mentoru sonra atama listesinden seçersiniz.
        Pasif kişiler ve açık ataması olanlar atlanır; sonuçta nedenleriyle gösterilir.
      </p>
      <Field label="Pozisyon" required>
        <select value={grup} onChange={(e) => { setGrup(e.target.value); clean(); }} data-autofocus>
          <option value="">Pozisyon seçin</option>
          {EGITIM_GRUPLARI.map((g) => <option key={g.key} value={g.key}>{g.label}</option>)}
        </select>
      </Field>
      {prog && !prog.hazir && <div className="notice is-warn" role="alert">{prog.neden}</div>}
      {prog && prog.hazir && (
        <p className="meta eg-program-satiri">
          Program: <b>{prog.ad}</b> · {on.atanacak} kişiye atanacak{on.atlanacak ? `, ${on.atlanacak} kişi atlanacak` : ''}.
        </p>
      )}
      <Field label="Başlangıç tarihi" required>
        <DateInput value={start} min={todayStr()} onChange={(e) => setStart(e.target.value)} />
      </Field>
      <div className="actions">
        <button className="btn" disabled={busy || !gonderilebilir || !start}>{busy ? 'Atanıyor…' : 'Hepsine ata'}</button>
        <button type="button" className="btn ghost" onClick={onClose}>Vazgeç</button>
      </div>
    </form>
  );
}

function TopluSonucu({ sonuc, onClose }) {
  const r = topluSonuc(sonuc);
  return (
    <div>
      <p className="dialog-text" role="status"><b>{r.ozet}</b></p>
      {r.atlanan.length > 0 && (
        <>
          <p className="meta">Atlananlar:</p>
          <ul className="eg-atlanan">
            {r.atlanan.map((x, i) => <li key={x.id || i}><b>{x.ad || 'Bilinmeyen kişi'}</b> — {x.neden}</li>)}
          </ul>
        </>
      )}
      <div className="actions"><button type="button" className="btn" onClick={onClose}>Kapat</button></div>
    </div>
  );
}

export function AtamaEkrani({ c, sekmeler }) {
  const [sayac, setSayac] = useState(0);
  const [busy, setBusy] = useState(false);
  const [pencere, setPencere] = useState(null); // { tur: 'ata' | 'toplu' | 'sonuc' | 'mentor', ... }
  const [gorunum, setGorunum] = useState('acik');
  const s = useLoad(yukle, sayac, [], BOS);
  const { atamalar, programs, sections } = s.data;
  const people = c.people || [];

  // Her işlem: tekrar tıklamayı engelle, hatayı göster, sonunda (hata olsa da) listeyi yenile. Başarıda true döner.
  async function calistir(is) {
    if (busy) return false;
    setBusy(true);
    try { await is(); return true; } catch (e) { toast(rpcHata(e), { error: true }); return false; } finally { setBusy(false); setSayac((n) => n + 1); }
  }
  const kisiyeAta = async (v) => {
    if (await calistir(() => ata({ db: supabase, ...v }))) { setPencere(null); toast('Eğitim atandı. İlk bölüm başlangıç gününde açılır.'); }
  };
  const topluAtaCalistir = async ({ group, start, atanacak }) => {
    const grup = EGITIM_GRUPLARI.find((g) => g.key === group);
    const onay = await ask({ title: `${atanacak} kişiye eğitim atansın mı?`, body: `${grup ? grup.label : ''} pozisyonundaki kişilere program mentorsuz atanır. Her atamayı sonra tek tek kapatabilirsiniz.`, confirm: 'Ata' });
    if (!onay) return;
    let sonuc = null;
    if (await calistir(async () => { sonuc = await topluAta({ db: supabase, group, start }); })) setPencere({ tur: 'sonuc', sonuc });
  };
  const mentoruKaydet = async (satir, v) => {
    if (await calistir(() => atamaDegistir({ db: supabase, assignmentId: satir.id, ...v }))) { setPencere(null); toast('Mentor güncellendi.'); }
  };
  const atamayiKapat = async (satir) => {
    if (busy) return;
    const onay = await ask({
      title: 'Atama kapatılsın mı?',
      body: `${satir.ad} kişisinin eğitim ataması kapatılır; ilerleme kayıtları silinmez. Kişi daha sonra yeniden atanabilir.`,
      confirm: 'Kapat', danger: true,
    });
    if (!onay) return;
    if (await calistir(() => atamaKapat({ db: supabase, assignmentId: satir.id }))) toast('Atama kapatıldı.');
  };

  const satirlar = atamalar.map((a) => atamaSatiri(a, people, programs));
  const tumu = satirlar.filter((x) => (gorunum === 'acik') === x.islemVar)
    .sort((a, b) => String(b.baslangic).localeCompare(String(a.baslangic)) || a.ad.localeCompare(b.ad, 'tr'));
  const kisiler = atanabilirKisiler(people, atamalar);

  return (
    <>
      <PageHead page="egitim" title="Atama" sub="Programı kişinin pozisyonundan gelir">
        <button type="button" className="btn" disabled={busy} onClick={() => setPencere({ tur: 'ata' })}>Kişiye ata</button>
        <button type="button" className="btn ghost" disabled={busy} onClick={() => setPencere({ tur: 'toplu' })}>Bir pozisyonun tümüne ata</button>
      </PageHead>
      {sekmeler}
      <div className="tabs"><Segmented label="Atamalar" value={gorunum} onChange={setGorunum} options={[['acik', 'Açık'], ['kapali', 'Kapalı']]} /></div>
      <Loaded s={s}>
        {tumu.length === 0 && <Empty title={gorunum === 'acik' ? 'Açık atama yok' : 'Kapalı atama yok'}>{gorunum === 'acik' ? '"Kişiye ata" ile başlayın.' : 'Tamamlanan veya kapatılan atamalar burada görünür.'}</Empty>}
        {tumu.map((x) => (
          <Satir key={x.id} baslik={x.ad}
            rozetler={<span className={`badge ${x.durum.ton}`}>{x.durum.etiket}</span>}
            meta={`${x.grupAdi} · ${x.mentorAd ? `Mentor: ${x.mentorAd}${x.yedekAd ? ` (yedek: ${x.yedekAd})` : ''}` : 'Mentor yok'} · Başlangıç ${fmtD(x.baslangic)}`}
            menu={x.islemVar ? [
              { label: 'Mentoru değiştir', onClick: () => setPencere({ tur: 'mentor', satir: x }) },
              { label: 'Atamayı kapat', danger: true, onClick: () => atamayiKapat(x) },
            ] : []} />
        ))}
      </Loaded>
      {pencere?.tur === 'ata' && (
        <Modal title="Kişiye eğitim ata" onClose={() => setPencere(null)}>
          <AtamaFormu kisiler={kisiler} people={people} programs={programs} sections={sections} busy={busy} onAta={kisiyeAta} onClose={() => setPencere(null)} />
        </Modal>
      )}
      {pencere?.tur === 'toplu' && (
        <Modal title="Bir pozisyonun tümüne ata" onClose={() => setPencere(null)} size="sm">
          <TopluFormu people={people} atamalar={atamalar} programs={programs} sections={sections} busy={busy} onAta={topluAtaCalistir} onClose={() => setPencere(null)} />
        </Modal>
      )}
      {pencere?.tur === 'sonuc' && (
        <Modal title="Toplu atama sonucu" onClose={() => setPencere(null)} size="sm">
          <TopluSonucu sonuc={pencere.sonuc} onClose={() => setPencere(null)} />
        </Modal>
      )}
      {pencere?.tur === 'mentor' && (
        <Modal title="Mentoru değiştir" subtitle={pencere.satir.ad} onClose={() => setPencere(null)} size="sm">
          <MentorDegistirFormu satir={pencere.satir} people={people} busy={busy} onKaydet={(v) => mentoruKaydet(pencere.satir, v)} onClose={() => setPencere(null)} />
        </Modal>
      )}
    </>
  );
}
