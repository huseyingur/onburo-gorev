'use client';
/* Envanter sayfası: #envanter/<sekme>/<ekip>. Sekmeler role göre; kurallar veritabanında da zorunlu (v86) */
import { useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { haftaSecenekleri } from '../lib/envanter/hesap';
import { todayStr, addDays, fmtD, fmtDT, teamOf } from '../lib/util';
import { useLoad, Loaded } from './data';
import { useHashRest } from './shell';
import { Segmented, Empty, Msg, ask, toast, errText } from './ui';
import { UrunlerTab, EKIPLER } from './envanter-urun';
import { useAyrilmaKorumasi } from './ayrilma';
import { TalepTab, TeslimTab, HaftaSecimi, useKirliBildir } from './envanter-talep';
import { GecmisTab } from './envanter-gecmis';

// Bellteam talebi yalnız görür, teslimi alır; ürün listesi ve geçmiş yalnız yönetimin
const teslimEkibi = c => c.isMgr || teamOf(c.me.user_group) === 'bellboy_buggy';
const SEKMELER = [
  { key: 'sayim', label: 'Sayım', gorur: () => true },
  { key: 'talep', label: 'Talep', gorur: teslimEkibi, Tab: TalepTab },
  { key: 'teslim', label: 'Teslim', gorur: teslimEkibi, Tab: TeslimTab },
  { key: 'urunler', label: 'Ürünler', gorur: c => c.isMgr, Tab: UrunlerTab },
  { key: 'gecmis', label: 'Geçmiş', gorur: c => c.isMgr, Tab: GecmisTab }
];

export function EnvanterPage({ c }) {
  const [istenenSekme, istenenEkip] = useHashRest().split('/');
  const sekmeler = SEKMELER.filter(x => x.gorur(c));
  const sekme = sekmeler.some(x => x.key === istenenSekme) ? istenenSekme : 'sayim';
  // Departman personeli adres ne derse desin yalnız kendi departmanını sayar; yönetim seçer
  const kendi = teamOf(c.me.user_group);
  const ekip = c.isMgr ? (Object.hasOwn(EKIPLER, istenenEkip) ? istenenEkip : kendi || 'resepsiyon') : kendi;
  // Hafta kendiliğinden seçilmez; Sayım ve Talep aynı seçimi paylaşır
  const [secilen, setSecilen] = useState('');
  const hafta = haftaSecenekleri(todayStr()).includes(secilen) ? secilen : '';
  const kirliRef = useRef(false);
  const Tab = sekmeler.find(x => x.key === sekme).Tab;
  return (<>
    {sekmeler.length > 1 && (
      <div className="toolbar">
        <Segmented label="Envanter bölümü" value={sekme} options={sekmeler.map(x => [x.key, x.label])} onChange={k => { window.location.hash = `envanter/${k}`; }} />
      </div>)}
    {Tab ? <Tab c={c} hafta={hafta} haftaSec={setSecilen} kirliRef={kirliRef} /> : (<>
      <div className="toolbar">
        {c.isMgr
          ? <Segmented label="Departman" value={ekip} options={Object.entries(EKIPLER)} onChange={k => { window.location.hash = `envanter/sayim/${k}`; }} />
          : <b>{EKIPLER[ekip]}</b>}
        <HaftaSecimi value={hafta} onChange={setSecilen} kirliRef={kirliRef} />
        {hafta && <span className="meta">{fmtD(hafta)} – {fmtD(addDays(hafta, 6))} haftası</span>}
      </div>
      {hafta ? <Sayim key={`${hafta}|${ekip}`} c={c} hafta={hafta} ekip={ekip} kirliRef={kirliRef} />
        : <Empty title="Haftayı seçin">Sayım hangi hafta için yapılıyorsa yukarıdan seçin.</Empty>}
    </>)}
  </>);
}

async function loadSayim(hafta, ekip) {
  const [urun, sayim, satir, once] = await Promise.all([
    supabase.from('env_urun').select('id,ad,paket').eq('aktif', true).contains('ekipler', [ekip]).order('ad'),
    supabase.from('env_sayim').select('created_by,created_at').eq('hafta', hafta).eq('ekip', ekip),
    supabase.from('env_sayim_satir').select('urun_id,adet').eq('hafta', hafta).eq('ekip', ekip),
    supabase.from('env_sayim_satir').select('urun_id,adet').eq('hafta', addDays(hafta, -7)).eq('ekip', ekip)
  ]);
  const error = urun.error || sayim.error || satir.error || once.error;
  if (error) throw error;
  return { urunler: urun.data, kayit: sayim.data[0] || null, adet: Object.fromEntries(satir.data.map(x => [x.urun_id, String(x.adet)])),
    once: Object.fromEntries(once.data.map(x => [x.urun_id, x.adet])) };
}

function Sayim({ c, hafta, ekip, kirliRef }) {
  const s = useLoad(() => loadSayim(hafta, ekip), c.ver, [hafta, ekip], { urunler: [], kayit: null, adet: {}, once: {} });
  const [yazilan, setYazilan] = useState({}); // yalnız elle değişen kutular; gerisi kayıtlı sayımdan gelir
  const [msg, setMsg] = useState('');
  const [busy, setBusy] = useState(false);
  const { urunler, kayit, adet, once } = s.data;
  const [temel, setTemel] = useState(null); // yazmaya başlarken ekrandaki kaydın zamanı
  const deger = id => yazilan[id] ?? adet[id] ?? '';
  const degisti = urunler.some(u => deger(u.id) !== (adet[u.id] ?? ''));
  useAyrilmaKorumasi(degisti, () => setYazilan({}));
  useKirliBildir(kirliRef, degisti);

  const kaydet = async e => {
    e.preventDefault();
    if (c.preview) return;
    // Boş kutu 0 demek değildir
    const bos = urunler.filter(u => !deger(u.id).trim());
    if (bos.length) return setMsg(`${bos.length} ürün boş: ${bos.map(u => u.ad).join(', ')}. Elde yoksa 0 yazın.`);
    const hatali = urunler.filter(u => !/^\d{1,9}$/.test(deger(u.id).trim()));
    if (hatali.length) return setMsg(`Yalnız tam sayı yazın: ${hatali.map(u => u.ad).join(', ')}.`);
    setBusy(true); setMsg('');
    const gonder = kontrol => supabase.rpc('env_sayim_kaydet', {
      p_hafta: hafta, p_ekip: ekip,
      p_satirlar: urunler.map(u => ({ urun_id: u.id, adet: Number(deger(u.id)) })),
      p_kontrol: kontrol, p_onceki: Object.keys(yazilan).length ? temel : kayit?.created_at ?? null
    });
    let { data, error } = await gonder(true);
    if (error?.code === 'EN409') {
      const onay = await ask({
        title: 'Bu sayım siz yazarken kaydedildi',
        body: 'Başka biri aynı departmanın sayımını kaydetti. Ekrandaki adetler onun üzerine yazılsın mı?',
        confirm: 'Üzerine yaz', cancel: 'Vazgeç', danger: true
      });
      if (!onay) { setBusy(false); c.bump(); return; } // yazılanlar kutularda kalır
      ({ data, error } = await gonder(false));
    }
    setBusy(false);
    if (error) setMsg(errText(error));
    else {
      // Yazılanlar artık kayıtlı sayım: başkasının sonraki kaydı ekrana yansıyabilsin
      s.setData(d => ({ ...d, kayit: { created_by: c.me.id, created_at: data }, adet: Object.fromEntries(urunler.map(u => [u.id, String(Number(deger(u.id)))])) }));
      setYazilan({});
      toast('Sayım kaydedildi.');
    }
    c.bump(); // hata "ürün listesi değişti" olabilir: liste her durumda yenilenir
  };

  return (
    <Loaded s={s}>
      {!urunler.length ? <Empty title="Sayılacak ürün yok">Ürün listesine bu departman için ürün eklenince burada görünür.</Empty> : (
        <form onSubmit={kaydet} noValidate>
          {kayit && <p className="meta">Kaydedildi: {fmtDT(kayit.created_at)}{c.names[kayit.created_by] ? ` · ${c.names[kayit.created_by]}` : ''}</p>}
          <table className="rtable">
            <thead><tr><th>Ürün</th><th>Önceki hafta</th><th>Eldeki adet</th></tr></thead>
            <tbody>{urunler.map(u => (
              <tr key={u.id}>
                <td className="lead">{u.ad}{u.paket > 1 && <span className="meta"> · paket {u.paket}</span>}</td>
                <td data-label="Önceki hafta">{once[u.id] ?? '—'}</td>
                <td data-label="Eldeki adet"><input className="num" inputMode="numeric" autoComplete="off" maxLength={9} disabled={busy || c.preview} aria-label={`${u.ad}: eldeki adet`}
                  value={deger(u.id)} onChange={e => { if (!Object.keys(yazilan).length) setTemel(kayit?.created_at ?? null); setYazilan(x => ({ ...x, [u.id]: e.target.value })); setMsg(''); }} /></td>
              </tr>))}
            </tbody>
          </table>
          <Msg>{msg}</Msg>
          {!c.preview && <div className="actions"><button className="btn" disabled={busy}>Sayımı kaydet</button></div>}
        </form>)}
    </Loaded>
  );
}
