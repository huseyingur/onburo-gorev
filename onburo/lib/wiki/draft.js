import { cleanBlocks, validateBlocks } from './blocks.js';

/* Bilgi Merkezi taslak akışı. `db` Supabase istemcisidir; testlerde sahtesi verilir (test/helpers/fake-db.mjs).
   Hatalar istemcinin döndürdüğü nesneyle (errText okur) veya Error ile fırlatılır. */

// Boş bir taslak ekler (yeni sayfa); yeni taslağın id'sini döner.
export async function startNewDraft({ db, category = 'prosedur' }) {
  const { data, error } = await db.from('wiki_drafts').insert({ category, title: '', blocks: [] }).select('id').single();
  if (error) throw error;
  return data.id;
}

async function mevcutTaslak(db, pageId) {
  const { data, error } = await db.from('wiki_drafts').select('id').eq('page_id', pageId).maybeSingle();
  if (error) throw error;
  return data ? data.id : null;
}

// Yayındaki bir sayfanın taslağını açar: varsa onun id'si; yoksa sayfanın kopyası eklenir.
// Aynı anda iki yönetici açarsa ikinci ekleme benzersizlik hatası (23505) verir; mevcut taslak yeniden seçilir.
// Sayfa yoksa veya arşivdeyse hata fırlatır.
export async function startEditDraft({ db, pageId }) {
  const onceki = await mevcutTaslak(db, pageId);
  if (onceki) return onceki;
  const { data: sayfa, error: sayfaHata } = await db.from('wiki_pages').select('id, category, title, blocks, archived_at').eq('id', pageId).maybeSingle();
  if (sayfaHata) throw sayfaHata;
  if (!sayfa) throw new Error('Sayfa bulunamadı.');
  if (sayfa.archived_at) throw new Error('Arşivdeki sayfa düzenlenemez; önce arşivden çıkarın.');
  const { data, error } = await db.from('wiki_drafts')
    .insert({ page_id: pageId, category: sayfa.category, title: sayfa.title, blocks: sayfa.blocks })
    .select('id').single();
  if (!error) return data.id;
  if (error.code !== '23505') throw error;
  const sonra = await mevcutTaslak(db, pageId);
  if (!sonra) throw error;
  return sonra;
}

const BASLIK_EN_COK = 120;

// Taslağı kaydeder. `expectedUpdatedAt` düzenleyicinin elindeki damgadır (metin; Date'e çevrilmez, mikrosaniye kaybolur).
// Aynı damgayı taşıyan satır yoksa (başkası araya girdi) 0 satır döner → conflict. Başarıda yeni damga metin olarak döner.
// → { ok:true, updatedAt } | { ok:false, kind:'invalid'|'conflict'|'error', error }
export async function saveDraft({ db, id, fields, expectedUpdatedAt }) {
  const blocks = cleanBlocks(fields.blocks);
  const kontrol = validateBlocks(blocks);
  if (!kontrol.ok) return { ok: false, kind: 'invalid', error: kontrol.error };
  const title = typeof fields.title === 'string' ? fields.title : '';
  if ([...title].length > BASLIK_EN_COK) return { ok: false, kind: 'invalid', error: `Başlık en çok ${BASLIK_EN_COK} karakter olabilir.` };
  const { data, error } = await db.from('wiki_drafts')
    .update({ category: fields.category, title, blocks })
    .eq('id', id).eq('updated_at', expectedUpdatedAt)
    .select('id, updated_at');
  if (error) return { ok: false, kind: 'error', error };
  if (!data || data.length === 0) return { ok: false, kind: 'conflict' };
  return { ok: true, updatedAt: data[0].updated_at };
}

// Taslağı yayınlar (veritabanındaki wiki_publish işlevi; damga uyuşmazsa "Taslak değişmiş" hatası verir).
// → { ok:true, pageId } | { ok:false, error }
export async function publishDraft({ db, id, expectedUpdatedAt }) {
  const { data, error } = await db.rpc('wiki_publish', { p_draft: id, p_expected_updated_at: expectedUpdatedAt });
  if (error) return { ok: false, error };
  return { ok: true, pageId: data };
}
