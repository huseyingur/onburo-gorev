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
