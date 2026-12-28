/* "Bu bilgi yanlış / anlamadım" bildirimi: kurallar wiki_feedback tablosundakiyle aynıdır (tür iki değerden biri, not en çok 1000 karakter). */

export const FEEDBACK_KINDS = { yanlis: 'Yanlış bilgi', anlamadim: 'Anlaşılmadı' };

const NOT_EN_COK = 1000;

// → { ok:true, value:{ kind, note } } | { ok:false, error }. Not zorunlu değildir; kırpılır, boşsa '' olur.
export function validateFeedback(input) {
  if (input === null || typeof input !== 'object') return { ok: false, error: 'Bildirim geçersiz.' };
  const { kind, note } = input;
  if (typeof kind !== 'string' || !Object.hasOwn(FEEDBACK_KINDS, kind)) return { ok: false, error: 'Bildirim türünü seçin.' };
  if (note !== undefined && note !== null && typeof note !== 'string') return { ok: false, error: 'Not metin olmalı.' };
  const temiz = (note || '').trim();
  if ([...temiz].length > NOT_EN_COK) return { ok: false, error: `Not en çok ${NOT_EN_COK} karakter olabilir.` };
  return { ok: true, value: { kind, note: temiz } };
}

// Bildirim satırı: bir Bilgi Merkezi sayfasına YA DA bir derse (alt bölüme) bağlanır; tabloda aynı kural var (wiki_feedback_hedef: tam biri dolu).
// hedef: { pageId } veya { subsectionId }. → { ok:true, value:{ page_id | subsection_id, kind, note } } | { ok:false, error }
export function feedbackRow(hedef, input) {
  const kimlik = (v) => (typeof v === 'string' && v !== '' ? v : null);
  const pageId = hedef && typeof hedef === 'object' ? kimlik(hedef.pageId) : null;
  const subsectionId = hedef && typeof hedef === 'object' ? kimlik(hedef.subsectionId) : null;
  if ((pageId === null) === (subsectionId === null)) return { ok: false, error: 'Bildirimin sayfası veya dersi belirsiz.' };
  const k = validateFeedback(input);
  if (!k.ok) return k;
  return { ok: true, value: pageId !== null ? { page_id: pageId, ...k.value } : { subsection_id: subsectionId, ...k.value } };
}
