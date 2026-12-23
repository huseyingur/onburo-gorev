'use client';
/* Sorumlu listesi: seçim hemen kaydedilmez, "Ata" ile onaylanır (klavyede ok tuşu yanlışlıkla atama yapmasın) */
import { useEffect, useState } from 'react';

export function AssignSelect({ value, onAssign, children, ...props }) {
  const [pick, setPick] = useState(value); const [busy, setBusy] = useState(false);
  useEffect(() => { setPick(value); }, [value]); // dışarıdan değişirse bekleyen seçim sıfırlanır
  const run = async () => {
    setBusy(true);
    try { await onAssign(pick); } finally { setBusy(false); setPick(value); }
  };
  return (<>
    <select {...props} value={pick} onChange={e => setPick(e.target.value)}>{children}</select>
    {pick !== value && <button type="button" className="btn sm" disabled={busy} onClick={run}>{pick ? 'Ata' : 'Atamayı kaldır'}</button>}
  </>);
}
