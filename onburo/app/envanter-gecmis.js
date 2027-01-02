'use client';
/* Envanter > Geçmiş (yalnız yönetim): hafta hafta sayım, talep, gelen, tüketim ve teslim belgeleri */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { haftaSecenekleri, tamToplam, toplamEldeki, gelenToplam, urunSatirlari, haftaTuketimi, talepFiltresi } from '../lib/envanter/hesap';
import { todayStr, addDays, fmtDT } from '../lib/util';
import { useLoad, Loaded, fetchAll } from './data';
import { Field, Empty, toast, errText } from './ui';
import { haftaAdi, talepAdi } from './envanter-talep';

// Sayımı ya da talebi olan haftalar, yeniden eskiye
async function loadHaftalar() {
  const [sayim, talep] = await Promise.all([
    supabase.from('env_sayim').select('hafta').order('hafta', { ascending: false }),
    fetchAll(() => supabase.from('env_talep').select('id,hafta'))
  ]);
  if (sayim.error) throw sayim.error;
  return [...new Set([...sayim.data, ...talep].map(x => x.hafta))].sort().reverse();
}

// Seçilen hafta ve bir öncesi (tüketim: önceki sayım + önceki haftada teslim alınan - bu sayım)
async function loadHafta(hafta) {
  const iki = [addDays(hafta, -7), hafta];
  const [urun, satir, talep] = await Promise.all([
    supabase.from('env_urun').select('id,ad,ekipler,aktif').order('ad'),
    Promise.all(iki.map(h => supabase.from('env_sayim_satir').select('urun_id,ekip,adet').eq('hafta', h))),
    supabase.from('env_talep').select('*, env_talep_satir(urun_id, talep, gelen)').or(talepFiltresi(hafta)).order('created_at')
  ]);
  const error = urun.error || satir[0].error || satir[1].error || talep.error;
  if (error) throw error;
  return { urunler: urun.data, onceki: satir[0].data, simdi: satir[1].data, talepler: talep.data };
}

export function GecmisTab({ c }) {
  const s = useLoad(loadHaftalar, c.ver, []);
  const [secilen, setSecilen] = useState('');
  const hafta = s.data.includes(secilen) ? secilen : s.data.find(h => h <= haftaSecenekleri(todayStr())[1]) || s.data[0];
  return (
    <Loaded s={s}>
      {!hafta ? <Empty title="Henüz geçmiş yok">İlk sayım ya da talepten sonra burada görünür.</Empty> : (<>
        <Field label="Hafta"><select value={hafta} onChange={e => setSecilen(e.target.value)}>{s.data.map(h => <option key={h} value={h}>{haftaAdi(h)} ({h.slice(0, 4)})</option>)}</select></Field>
        <Hafta key={hafta} c={c} hafta={hafta} />
      </>)}
    </Loaded>
  );
}

function Hafta({ c, hafta }) {
  const s = useLoad(() => loadHafta(hafta), c.ver, [hafta], null);
  return <Loaded s={s}>{s.data && <HaftaTablosu c={c} hafta={hafta} d={s.data} />}</Loaded>;
}

function HaftaTablosu({ c, hafta, d }) {
  const talepler = d.talepler.filter(t => t.hafta === hafta);
  const istenen = toplamEldeki(talepler.flatMap(t => t.env_talep_satir.map(x => ({ urun_id: x.urun_id, adet: x.talep }))));
  const sayilan = toplamEldeki(d.urunler.flatMap(u => urunSatirlari(d.simdi, u)));
  const gelen = gelenToplam(d.talepler, hafta);
  const urunler = d.urunler.filter(u => u.aktif || sayilan.has(u.id) || istenen.has(u.id));

  const belgeAc = async yol => {
    const w = window.open('', '_blank'); // tıklama anında aç (açılır pencere engelleyicileri için)
    if (!w) { toast('Pop-up engellendi. Bu site için pop-up iznini açıp tekrar deneyin.', { error: true }); return; }
    const { data, error } = await supabase.storage.from('envanter-belge').createSignedUrl(yol, 300);
    if (data?.signedUrl) { w.location.href = data.signedUrl; return; }
    w.close();
    toast(`Belge açılamadı${error ? `: ${errText(error)}` : ''}. Tekrar deneyin.`, { error: true });
  };

  return (<>
    <table className="rtable">
      <thead><tr><th>Ürün</th><th>Sayım</th><th>Talep</th><th>Gelen</th><th>Tüketim (önceki hafta)</th></tr></thead>
      <tbody>{urunler.map(u => {
        const tam = tamToplam(d.simdi, u);
        return (
          <tr key={u.id}>
            <td className="lead">{u.ad}</td>
            <td data-label="Sayım">{tam ?? (sayilan.has(u.id) ? `${sayilan.get(u.id)} (eksik)` : '—')}</td>
            <td data-label="Talep">{istenen.get(u.id) ?? '—'}</td>
            <td data-label="Gelen">{gelen.get(u.id) ?? '—'}</td>
            <td data-label="Tüketim (önceki hafta)">{haftaTuketimi(u, { hafta, ...d }) ?? '—'}</td>
          </tr>);
      })}
      </tbody>
    </table>
    <h3>Talepler ve belgeler</h3>
    {!talepler.length && <p className="meta">Bu hafta talep açılmadı.</p>}
    {talepler.map(t => (
      <div key={t.id} className="hn">
        {talepAdi(t)} · {fmtDT(t.created_at)}
        <div className="meta">{t.teslim_at ? `Teslim alındı: ${fmtDT(t.teslim_at)}${c.names[t.teslim_by] ? ` · ${c.names[t.teslim_by]}` : ''}` : 'Teslim bekliyor'}</div>
        {t.belge_path && <button type="button" className="linkbtn inl" onClick={() => belgeAc(t.belge_path)}>Belgeyi aç</button>}
      </div>))}
  </>);
}
