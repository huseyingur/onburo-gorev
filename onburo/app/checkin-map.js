'use client';
/* Oda tipi eşleştirme: bir voucher ifadesi birden fazla PMS koduna bağlanabilir */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { ROOMS } from '../lib/checkin/rooms';
import { key } from '../lib/checkin/text';
import { toast, errText } from './ui';

const AGENCIES = ['MTS Tur', 'TourPlus', 'Peninsula / CB Travel', 'Cyprus Royal Tourism', 'DE-BASE Tour', 'Booking.com'];

function MapRow({ row, edit, reload }) {
  const [x, setX] = useState(row);
  const toggle = c => setX({ ...x, pms_codes: x.pms_codes.includes(c) ? x.pms_codes.filter(y => y !== c) : [...x.pms_codes, c] });
  const done = async q => {
    const { data, error } = await q.select('voucher_key');
    if (error || !data?.length) return toast(error ? errText(error) : 'Kaydedilemedi (yetki).', { error: true });
    toast('Eşleştirme güncellendi.'); reload();
  };
  const save = () => done(supabase.from('checkin_room_map').upsert({ acente: x.acente, voucher_key: key(x.label), label: x.label.trim(), pms_codes: x.pms_codes }, { onConflict: 'acente,voucher_key' }));
  const del = () => done(supabase.from('checkin_room_map').delete().match({ acente: row.acente, voucher_key: row.voucher_key }));
  const fixed = !!row.voucher_key || row.unknown;
  return (<div className="card">
    <div className="inline">
      <select aria-label="Acente" value={x.acente} disabled={fixed || !edit} onChange={e => setX({ ...x, acente: e.target.value })}>
        <option value="">Tüm acenteler</option>{[...new Set([...AGENCIES, x.acente].filter(Boolean))].map(a => <option key={a}>{a}</option>)}
      </select>
      <input aria-label="Voucherda yazan" placeholder="Voucherda yazan oda tipi" value={x.label} disabled={fixed || !edit} onChange={e => setX({ ...x, label: e.target.value })} />
    </div>
    <div className="inline" style={{ flexWrap: 'wrap', margin: '8px 0' }}>
      {ROOMS.map(([c, n]) => <button key={c} type="button" title={n} disabled={!edit} aria-pressed={x.pms_codes.includes(c)} className={`btn sm ${x.pms_codes.includes(c) ? '' : 'ghost'}`} onClick={() => toggle(c)}>{c}</button>)}
    </div>
    {edit && <div className="inline">
      <button type="button" className="btn sm" disabled={!key(x.label) || !x.pms_codes.length} onClick={save}>Kaydet</button>
      {row.voucher_key && <button type="button" className="btn ghost sm" onClick={del}>Sil</button>}
    </div>}
  </div>);
}

export function RoomMap({ rows, edit, reload }) {
  return (<>
    <h2>Oda tipi eşleştirme</h2>
    {rows.map(r => <MapRow key={r.acente + r.voucher_key} row={r} edit={edit} reload={reload} />)}
    {edit && <><p className="meta">Yeni eşleştirme</p><MapRow key={'new' + rows.length} row={{ acente: '', label: '', pms_codes: [] }} edit reload={reload} /></>}
  </>);
}

export function UnknownRooms({ rows, map, edit, reload }) {
  const list = new Map(rows.filter(r => r.unknownRoom && !map.some(m => m.voucher_key === key(r.unknownRoom) && (!m.acente || m.acente === r.template)))
    .map(r => [r.template + key(r.unknownRoom), { acente: r.template, label: r.unknownRoom, pms_codes: [], unknown: true }]));
  if (!list.size) return null;
  return (<>
    <h2>Tanınmayan oda tipleri</h2>
    <p className="meta">PMS kodlarını seçip kaydedin, ardından “Karşılaştır”a yeniden basın.</p>
    {[...list].map(([k, r]) => <MapRow key={k} row={r} edit={edit} reload={reload} />)}
  </>);
}
