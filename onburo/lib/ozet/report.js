/* Vardiya özeti modeli (saf). vardiya_ozeti() çıktısından hem ekran hem PDF (lib/pdf.js) aynı modeli kullanır. */
import { DURUM } from '../onay.js';

const fmt = iso => (iso ? new Date(iso).toLocaleString('tr-TR', { timeZone: 'Europe/Nicosia', day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit' }) : '—');
const day = d => (d ? d.split('-').reverse().join('.') : '—');
const stamp = (who, at) => (at ? `${who || '—'} (${fmt(at)})` : '—');
const VARDIYA = { A: 'A Vardiyası', B: 'B Vardiyası', C: 'C Vardiyası' };

const TUR = { kayit: 'Kayıt belgesi kontrolü', voucher: 'Voucher kontrolü', eksik: 'Eksik bilgi kontrolü' };

export function ozetReport(o) {
  const k = o.kapanis; const snap = k.snapshot || {};
  const done = o.gorevler.filter(t => t.status === 'done');
  const cancelled = o.gorevler.filter(t => t.status === 'cancelled');
  const late = t => t.due_at && new Date(t.at) > new Date(t.due_at);
  const waiting = o.kontroller.filter(x => x.status === 'bekliyor');
  const karar = x => (x.status === 'onaylandi' || x.status === 'geri'
    ? `${x.status === 'geri' ? 'Geri gönderen' : 'Onaylayan'}: ${stamp(x.decided_by, x.decided_at)}${x.note ? ` · ${x.note}` : ''}`
    : DURUM[x.status] || x.status);
  return {
    title: 'Vardiya Özeti', fileName: `vardiya-ozeti-${k.duty_date}-${k.shift}.pdf`,
    status: k.status === 'kapali' ? 'Kapatıldı' : 'Devralan imzası bekliyor',
    summary: [['Onay bekleyen', waiting.length], ['Tamamlanan görev', done.length], ['Geç tamamlanan', done.filter(late).length], ['İptal', cancelled.length], ['Devredilen', (snap.tasks || []).length]],
    meta: [['Vardiya', `${day(k.duty_date)} · ${VARDIYA[k.shift]}`], ['Devreden', stamp(k.giver, k.giver_at)], ['Devralan', stamp(k.receiver, k.receiver_at)]],
    sections: [
      { title: 'Onay bekleyenler', head: ['Kontrol', 'Yapan', 'Gönderen'], empty: 'Onay bekleyen kontrol yok.',
        rows: waiting.map(x => [x.tur, x.who || '—', stamp(x.submitted_by, x.submitted_at)]) },
      { title: 'Kontroller', head: ['Kontrol', 'Yapan', 'Onaya gönderen', 'Sonuç'], empty: 'Bu vardiyada kontrol kaydı yok.',
        rows: o.kontroller.map(x => [x.tur, x.who || '—', stamp(x.submitted_by, x.submitted_at), karar(x)]) },
      { title: 'Atlanan kontroller', head: ['Kontrol', 'Atlayan', 'Sebep', 'Saat'], empty: 'Atlanan kontrol yok.',
        rows: (snap.atlamalar || []).map(x => [TUR[x.tur] || x.tur, x.who || '—', x.sebep, fmt(x.at)]) },
      { title: 'Tamamlanan görevler', head: ['Görev', 'Tamamlayan', 'Saat', 'Durum'], empty: 'Tamamlanan görev yok.',
        rows: done.map(t => [t.title, t.who || '—', fmt(t.at), late(t) ? 'Gecikti' : 'Zamanında']) },
      { title: 'İptal edilen görevler', head: ['Görev', 'İptal eden', 'Saat', 'Sebep'], empty: 'İptal edilen görev yok.',
        rows: cancelled.map(t => [t.title, t.who || '—', fmt(t.at), t.reason || '—']) },
      { title: 'Checklist', head: ['Görev', 'Tamamlayan', 'Saat'], empty: 'Checklist görevi yok.',
        rows: (snap.checklist || []).map(t => [t.title, t.status === 'cancelled' ? `İptal: ${t.cancel_reason || ''}` : t.done_by || '—', fmt(t.done_at)]) },
      { title: 'Devredilen görevler', head: ['Görev', 'Sorumlu', 'Sebep'], empty: 'Devredilen görev yok.',
        rows: (snap.tasks || []).map(t => [t.title, t.who || '—', t.reason || '—']) },
      { title: 'Vardiya notları', head: ['Not', 'Yazan', 'Saat'], empty: 'Bu vardiyada not yazılmadı.',
        rows: o.notlar.map(n => [n.body, n.who || '—', fmt(n.at)]) },
      { title: 'Trace / Takip', head: ['Takip', 'Açan', 'Kapatan'], empty: 'Açılan veya kapatılan takip yok.',
        rows: o.takipler.map(t => [t.title, stamp(t.acan, t.acildi), t.kapandi ? stamp(t.kapatan, t.kapandi) : 'Açık']) },
      { title: 'İletişim sorumluları', head: ['Kanal', 'Sorumlu'], empty: 'Kanal ataması yok.',
        rows: o.kanallar.map(x => [x.name, x.who || '—']) },
    ],
  };
}
