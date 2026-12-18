'use client';
/* Bilgi Merkezi bildirimleri: personelin "Bu bilgi yanlış / anlamadım" formu ve yöneticinin listesi.
   Asıl yetki veritabanındadır (RLS): herkes kendi adına ekler, yalnızca yazarlar okur ve çözer. */
import { useState } from 'react';
import { supabase } from '../lib/supabase';
import { FEEDBACK_KINDS, validateFeedback } from '../lib/wiki/feedback';
import { startEditDraft } from '../lib/wiki/draft';
import { tarihSaat } from '../lib/wiki/date';
import { wikiHref } from '../lib/wiki/route';
import { groupName } from './common';
import { useLoad, Loaded } from './data';
import { Empty, Field, Modal, Msg, toast, errText } from './ui';

const KIND_ACIKLAMA = {
  yanlis: ['Bilgi yanlış veya güncel değil', 'Uygulamada farklı yapılıyor'],
  anlamadim: ['Anlamadım', 'Daha açık anlatılmalı'],
};

/* Sayfadan açılan bildirim penceresi */
export function FeedbackSheet({ page, onClose }) {
  const [kind, setKind] = useState('yanlis');
  const [note, setNote] = useState('');
  const [hata, setHata] = useState('');
  const [busy, setBusy] = useState(false);

  async function gonder(e) {
    e.preventDefault();
    if (busy) return;
    const k = validateFeedback({ kind, note });
    if (!k.ok) { setHata(k.error); return; }
    setHata('');
    setBusy(true);
    // .select() yok: personelin okuma yetkisi yoktur, eklenen satırı geri okumaya çalışmak hata verir
    const { error } = await supabase.from('wiki_feedback').insert({ page_id: page.id, kind: k.value.kind, note: k.value.note });
    setBusy(false);
    if (error) { setHata(errText(error)); return; }
    toast('Bildiriminiz yöneticiye iletildi.');
    onClose();
  }

  return (
    <Modal title="Bu sayfada sorun ne?" subtitle={page.title} onClose={onClose} size="sm">
      <form onSubmit={gonder}>
        <fieldset className="wk-kind">
          <legend className="sr">Bildirim türü</legend>
          {Object.keys(FEEDBACK_KINDS).map((k) => (
            <label key={k} className="wk-kind-sec">
              <input type="radio" name="wk-kind" checked={kind === k} onChange={() => setKind(k)} />
              <span><b>{KIND_ACIKLAMA[k][0]}</b><span className="meta">{KIND_ACIKLAMA[k][1]}</span></span>
            </label>
          ))}
        </fieldset>
        <Field label="Not" optional>
          <textarea rows={3} maxLength={1000} value={note} onChange={(e) => setNote(e.target.value)} data-autofocus />
        </Field>
        <p className="notice" role="note">Bildiriminiz adınızla yöneticiye iletilir.</p>
        <Msg>{hata}</Msg>
        <div className="actions">
          <button className="btn" disabled={busy}>{busy ? 'Gönderiliyor…' : 'Gönder'}</button>
          <button type="button" className="btn ghost" onClick={onClose}>Vazgeç</button>
        </div>
      </form>
    </Modal>
  );
}

const BOS = [];
const SELECT = 'id, page_id, kind, note, created_by, created_at, resolved_at, resolved_by, page:wiki_pages(title, archived_at)';
const yukle = (cozulen) => async () => {
  const q = supabase.from('wiki_feedback').select(SELECT);
  const { data, error } = await (cozulen
    ? q.not('resolved_at', 'is', null).order('resolved_at', { ascending: false }).limit(100)
    : q.is('resolved_at', null).order('created_at', { ascending: false }).limit(500));
  if (error) throw error;
  return data || [];
};

/* Yönetici listesi: açık bildirimler, ya da (resolved) son 100 çözülen */
export function FeedbackList({ c, resolved }) {
  const s = useLoad(yukle(!!resolved), c.ver, [!!resolved], BOS);
  const [busy, setBusy] = useState(false);
  const kisi = (id) => c.people.find((p) => p.id === id);

  async function islem(is, tamam) {
    if (busy) return;
    setBusy(true);
    try { await is(); if (tamam) toast(tamam); } catch (e) { toast(errText(e), { error: true }); } finally { setBusy(false); }
  }
  const duzenle = (f) => islem(async () => { window.location.hash = wikiHref.edit(await startEditDraft({ db: supabase, pageId: f.page_id })); });
  const cozuldu = (f) => islem(async () => {
    const { data, error } = await supabase.from('wiki_feedback').update({ resolved_at: new Date().toISOString() }).eq('id', f.id).select('id');
    if (error) throw error;
    if (!data || data.length === 0) throw new Error('Bildirim güncellenemedi (yetki yok veya silinmiş).');
    c.bump();
  }, 'Çözüldü olarak işaretlendi');

  return (
    <Loaded s={s}>
      {s.data.length === 0 && <Empty title={resolved ? 'Çözülmüş bildirim yok.' : 'Açık bildirim yok.'} />}
      {s.data.map((f) => {
        const k = kisi(f.created_by);
        const arsivde = !!(f.page && f.page.archived_at);
        return (
          <article key={f.id} className="wk-bildirim">
            <div className="wk-bildirim-ust">
              <span className={`badge ${f.kind === 'yanlis' ? 'is-urgent' : 'is-info'}`}>{FEEDBACK_KINDS[f.kind] || f.kind}</span>
              {f.page && !arsivde
                ? <a href={wikiHref.page(f.page_id)}><b>{f.page.title}</b></a>
                : <b>{f.page ? f.page.title : 'Silinmiş sayfa'}</b>}
              {arsivde && <span className="badge">Arşivde</span>}
            </div>
            <p className={f.note ? 'wk-bildirim-not' : 'meta'}>{f.note ? `“${f.note}”` : 'Not yazılmamış.'}</p>
            <p className="meta">
              {c.names[f.created_by] || 'Bilinmeyen kullanıcı'}{k ? ` · ${groupName(k)}` : ''} · {tarihSaat(f.created_at)}
              {resolved && f.resolved_at && ` · Çözüldü: ${c.names[f.resolved_by] || '—'} · ${tarihSaat(f.resolved_at)}`}
            </p>
            <div className="wk-bildirim-alt">
              {f.page && !arsivde && <button type="button" className="btn ghost sm" disabled={busy} onClick={() => duzenle(f)}>Sayfayı düzenle</button>}
              {!resolved && <button type="button" className="btn sm" disabled={busy} onClick={() => cozuldu(f)}>Çözüldü</button>}
            </div>
          </article>
        );
      })}
      {resolved && s.data.length >= 100 && <p className="meta">Son 100 çözülen bildirim gösteriliyor.</p>}
    </Loaded>
  );
}
