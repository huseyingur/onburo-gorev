-- v58 KONTROL SORGULARI — Supabase branch'inde, migration_v58.sql çalıştırıldıktan SONRA, SQL Editor'de tek tek çalıştırın.
-- Üçü de bir şey kalıcı olarak yazmaz. (Yerel testlerde stub kullanıldığı için bunları gerçek veritabanında görmek gerekir.)

-- ===== 1) Fotoğraf politikaları yalnızca wiki-foto deposuna bağlı mı? =====
-- BEKLENEN: 3 satır (SELECT, INSERT, DELETE); her satırın qual / with_check metni "bucket_id = 'wiki-foto'" ile başlar.
select policyname, cmd, qual, with_check
from pg_policies
where schemaname = 'storage' and tablename = 'objects' and policyname like 'wiki\_foto%'
order by policyname;

-- ===== 2) Yetkiler =====
-- 2a) BEKLENEN: anon için HİÇ satır yok. authenticated: wiki_pages, wiki_page_versions, wiki_feedback → yalnızca SELECT;
--     wiki_drafts → SELECT ve DELETE. (INSERT / UPDATE / DELETE başka satırda görünüyorsa SORUN var.)
select table_name, grantee, privilege_type
from information_schema.role_table_grants
where table_schema = 'public'
  and table_name in ('wiki_pages', 'wiki_drafts', 'wiki_feedback', 'wiki_page_versions')
  and grantee in ('anon', 'authenticated')
order by table_name, grantee, privilege_type;

-- 2b) Sütun yetkileri. BEKLENEN (authenticated):
--   wiki_pages    UPDATE: archived_at, sort_order
--   wiki_drafts   INSERT: blocks, category, page_id, title      UPDATE: blocks, category, title
--   wiki_feedback INSERT: kind, note, page_id                   UPDATE: resolved_at
select table_name, privilege_type, string_agg(column_name, ', ' order by column_name) as sutunlar
from information_schema.column_privileges
where table_schema = 'public'
  and table_name in ('wiki_pages', 'wiki_drafts', 'wiki_feedback', 'wiki_page_versions')
  and grantee in ('anon', 'authenticated')
  and privilege_type in ('INSERT', 'UPDATE')
group by table_name, privilege_type
order by table_name, privilege_type;

-- ===== 3) Yayın + arşivleme denetim kaydı =====
-- Bir Yönetici gibi davranıp DENEME sayfası yayınlar, günceller, arşivler; denetim kaydını ve sürüm sayısını gösterir;
-- sonunda KASTEN hata verir, böylece hiçbir şey kalıcı olmaz. Kırmızı "KONTROL SONUCU" hatası görmeniz doğrudur.
-- BEKLENEN: 3 satır: INSERT ("blocks": "1 blok"), UPDATE ("blocks": "değişti"), UPDATE (archived_at: [null, tarih]).
--           (Hepsi tek işlemde olduğu için published_at ikinci satırda değişmiş görünmez; gerçek kullanımda ayrıca görünür.)
--           "birinci metin" / "ikinci metin" denetim kaydında GÖRÜNMEMELİ. sürüm_sayisi = 1.
do $$
declare uid uuid; d wiki_drafts; pid uuid; r jsonb; v bigint;
begin
  select id into uid from profiles where role = 'admin' and active limit 1;
  perform set_config('request.jwt.claim.sub', uid::text, true);
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  set local role authenticated;
  insert into wiki_drafts (category, title, blocks)
    values ('otel', 'KONTROL - silinecek', '[{"type":"text","text":"birinci metin"}]') returning * into d;
  pid := wiki_publish(d.id, d.updated_at);
  insert into wiki_drafts (page_id, category, title, blocks)
    values (pid, 'otel', 'KONTROL - silinecek', '[{"type":"text","text":"ikinci metin"}]') returning * into d;
  perform wiki_publish(d.id, d.updated_at);
  update wiki_pages set archived_at = now() where id = pid;
  select jsonb_agg(jsonb_build_object('islem', action, 'etiket', label, 'ayrinti', details) order by id) into r from audit_log where row_id = pid;
  select count(*) into v from wiki_page_versions where page_id = pid;
  raise exception E'KONTROL SONUCU (bu hata kasıtlıdır, her şey geri alındı)\nsürüm_sayisi = %\n%', v, jsonb_pretty(r);
end $$;
