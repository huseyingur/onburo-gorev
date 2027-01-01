'use client';
/* Envanter > Ürünler: tek ürün listesi (yalnız yönetim). Ürün silinmez, pasife alınır */
import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { supabase } from '../lib/supabase';
import { paketKati } from '../lib/envanter/hesap';
import { guardLeave } from '../lib/navguard';
import { useLoad, Loaded } from './data';
import { Modal, Field, Empty, Msg, ask, toast, errText } from './ui';

export const EKIPLER = { resepsiyon: 'Resepsiyon', bellboy_buggy: 'Bellteam', rezidans: 'Rezidans' };
/* Yazılmış ama kaydedilmemiş bilgi varken sekme / departman / sayfa değiştirme ve yenileme sorulur.
   vazgec: "ayrıl" denince yazılanları siler (aynı ekran açık kalırsa da koruma yeniden kurulabilsin) */
export function useAyrilmaKorumasi(kirli, vazgec) {
  const son = useRef(vazgec);
  useLayoutEffect(() => { son.current = vazgec; });
  useEffect(() => {
    if (!kirli) return;
    return guardLeave(window, () => true, async () => {
      const ayril = await ask({ title: 'Kaydedilmemiş bilgi var', body: 'Ayrılırsanız yazdıklarınız silinir.', confirm: 'Kaydetmeden ayrıl', cancel: 'Düzenlemeye dön', danger: true });
      if (ayril) son.current();
      return ayril;
    });
  }, [kirli]);
}

const TURLER = { yogunluk: 'Yoğunluğa bağlı', sabit: 'Sabit' };
const YENI = { ad: '', paket: 1, tur: 'yogunluk', ekipler: ['resepsiyon'], minimum: 0, talep_miktari: '', kisi_basi: 1 };

const loadUrunler = async () => {
  const { data, error } = await supabase.from('env_urun').select('*').order('ad');
  if (error) throw error;
  return data;
};

export function UrunlerTab({ c }) {
  const s = useLoad(loadUrunler, c.ver, []);
  const [ed, setEd] = useState(null); // düzenlenen ürün; yeni üründe id yok
  const setAktif = async u => {
    const { data, error } = await supabase.from('env_urun').update({ aktif: !u.aktif }).eq('id', u.id).select('id');
    if (error || !data.length) { toast(error ? errText(error) : 'Kaydedilemedi: yetkiniz yok.', { error: true }); return; }
    toast(u.aktif ? 'Ürün pasife alındı.' : 'Ürün aktife alındı.'); c.bump();
  };
  return (<>
    {!c.preview && <div className="toolbar"><button type="button" className="btn" onClick={() => setEd(YENI)}>Yeni ürün</button></div>}
    <Loaded s={s}>
      {!s.data.length ? <Empty title="Henüz ürün yok">Sayım ve talep bu listedeki ürünlerle yapılır.</Empty> : (
        <table className="rtable">
          <thead><tr><th>Ürün</th><th>Tür</th><th>Sayan</th><th>Paket</th><th>Minimum</th><th>Talep hesabı</th><th>Durum</th>{!c.preview && <th />}</tr></thead>
          <tbody>{s.data.map(u => (
            <tr key={u.id}>
              <td className="lead">{u.ad}</td>
              <td data-label="Tür">{TURLER[u.tur]}</td>
              <td data-label="Sayan">{u.ekipler.map(e => EKIPLER[e]).join(', ')}</td>
              <td data-label="Paket">{u.paket}</td>
              <td data-label="Minimum">{u.minimum}</td>
              <td data-label="Talep hesabı">{u.tur === 'sabit' ? `${u.talep_miktari} adet` : `Kişi başı ${Number(u.kisi_basi).toLocaleString('tr-TR')}`}</td>
              <td data-label="Durum"><span className={`badge ${u.aktif ? 'is-ok' : ''}`}>{u.aktif ? 'Aktif' : 'Pasif'}</span></td>
              {!c.preview && <td className="act">
                <button type="button" className="btn ghost sm" aria-label={`Düzenle: ${u.ad}`} onClick={() => setEd(u)}>Düzenle</button>{' '}
                <button type="button" className="btn ghost sm" aria-label={`${u.aktif ? 'Pasife al' : 'Aktife al'}: ${u.ad}`} onClick={() => setAktif(u)}>{u.aktif ? 'Pasife al' : 'Aktife al'}</button>
              </td>}
            </tr>))}
          </tbody>
        </table>)}
    </Loaded>
    {ed && !c.preview && (
      <Modal title={ed.id ? 'Ürünü düzenle' : 'Yeni ürün'} onClose={() => setEd(null)}>
        <UrunForm urun={ed} onCancel={() => setEd(null)} onSaved={() => { setEd(null); toast('Ürün kaydedildi.'); c.bump(); }} />
      </Modal>)}
  </>);
}

function UrunForm({ urun, onCancel, onSaved }) {
  const [f, setF] = useState({ ...urun, talep_miktari: urun.talep_miktari ?? '' });
  const [msg, setMsg] = useState('');
  const [busy, setBusy] = useState(false);
  const set = (k, v) => setF(x => ({ ...x, [k]: v }));
  const sabit = f.tur === 'sabit';

  const submit = async e => {
    e.preventDefault();
    const ad = f.ad.trim();
    const paket = Number(f.paket);
    const minimum = String(f.minimum).trim() ? Number(f.minimum) : NaN; // boş kutu 0 sayılmaz
    const talep = sabit ? Number(f.talep_miktari) : null;
    const kisi = Number(String(f.kisi_basi).replace(',', '.'));
    if (!ad) return setMsg('Ürün adını yazın.');
    if (!Number.isInteger(paket) || paket < 1) return setMsg('Paket adedi 1 veya daha büyük bir tam sayı olmalı.');
    if (!f.ekipler.length) return setMsg('En az bir sayan departman seçin.');
    if (!Number.isInteger(minimum) || minimum < 0) return setMsg('Minimum 0 veya daha büyük bir tam sayı olmalı.');
    if (sabit && (!Number.isInteger(talep) || talep < 1 || !paketKati(talep, paket))) return setMsg(`Talep miktarı paket adedinin (${paket}) katı olmalı.`);
    if (!sabit && !(kisi > 0)) return setMsg('Kişi başı adet 0’dan büyük olmalı.');
    const row = { ad, paket, tur: f.tur, ekipler: f.ekipler, minimum, talep_miktari: talep, kisi_basi: kisi > 0 ? kisi : 1 };
    setBusy(true); setMsg('');
    const q = urun.id ? supabase.from('env_urun').update(row).eq('id', urun.id) : supabase.from('env_urun').insert(row);
    const { data, error } = await q.select('id');
    setBusy(false);
    if (error || !data.length) return setMsg(error ? errText(error) : 'Kaydedilemedi: yetkiniz yok.');
    onSaved();
  };

  return (
    <form onSubmit={submit} noValidate>
      <Field label="Ürün adı" required><input value={f.ad} onChange={e => set('ad', e.target.value)} maxLength={100} data-autofocus /></Field>
      <div className="grid">
        <Field label="Tür"><select value={f.tur} onChange={e => set('tur', e.target.value)}>{Object.entries(TURLER).map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></Field>
        <Field label="Paket adedi" hint="Talep bu sayının katı olur." required><input type="number" inputMode="numeric" min="1" value={f.paket} onChange={e => set('paket', e.target.value)} /></Field>
        <Field label="Minimum" hint="Tüm departmanların toplam eldekiyle karşılaştırılır." required><input type="number" inputMode="numeric" min="0" value={f.minimum} onChange={e => set('minimum', e.target.value)} /></Field>
        {sabit
          ? <Field label="Talep miktarı" hint="Eldeki minimuma inince istenir." required><input type="number" inputMode="numeric" min="1" value={f.talep_miktari} onChange={e => set('talep_miktari', e.target.value)} /></Field>
          : <Field label="Kişi başı adet" required><input inputMode="decimal" value={f.kisi_basi} onChange={e => set('kisi_basi', e.target.value)} /></Field>}
      </div>
      <div className="field">
        <span className="label">Sayan departman</span>
        <div className="pills" role="group" aria-label="Sayan departman">
          {Object.entries(EKIPLER).map(([k, l]) => (
            <label key={k} className="pill"><input type="checkbox" checked={f.ekipler.includes(k)} onChange={e => set('ekipler', e.target.checked ? [...f.ekipler, k] : f.ekipler.filter(x => x !== k))} />{l}</label>))}
        </div>
      </div>
      <Msg>{msg}</Msg>
      <div className="actions">
        <button className="btn" disabled={busy}>Kaydet</button>
        <button type="button" className="btn ghost" onClick={onCancel}>Vazgeç</button>
      </div>
    </form>
  );
}
