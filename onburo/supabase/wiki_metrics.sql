-- Bilgi Merkezi ölçümleri — MİGRASYON DEĞİLDİR, schema.sql'e eklenmez.
-- Supabase SQL Editor'de elle çalıştırılır (her sorgu ayrı ayrı seçilip çalıştırılabilir).
-- Yalnızca okur (select); hiçbir veriyi değiştirmez. Kaç kez çalıştırılırsa çalıştırılsın zararsızdır.
-- Tablolar: wiki_pages, wiki_feedback. (Denetim kaydı audit_log içeriği tutmaz; eski içerik için wiki_page_versions.)
-- Önerilen kullanım: ayda bir çalıştırıp sonuçları not edin; trendi tek tek sayılardan çok değişim gösterir.

-- 1) Açık bildirimler: kaç tane var, en eskisi kaç günlük?
--    En eski bildirim uzun süredir duruyorsa bildirimler okunmuyor demektir.
select
  count(*)                                                    as acik_bildirim,
  count(*) filter (where kind = 'yanlis')                     as yanlis_bilgi,
  count(*) filter (where kind = 'anlamadim')                  as anlasilmadi,
  min(created_at)                                             as en_eski_tarih,
  round(extract(epoch from (now() - min(created_at))) / 86400.0, 1) as en_eski_gun
from public.wiki_feedback
where resolved_at is null;

-- 2) Bildirimlerin çözülme süresi (gün): ortanca ve toplam çözülen sayısı.
--    Ortanca (medyan) kullanılır; tek bir unutulmuş bildirim ortalamayı bozar.
select
  count(*) as cozulen,
  round((percentile_cont(0.5) within group (order by extract(epoch from (resolved_at - created_at)))
         / 86400.0)::numeric, 1) as ortanca_cozulme_gunu
from public.wiki_feedback
where resolved_at is not null;

-- 3) Son 90 günde güncellenmemiş yayındaki sayfaların sayısı (arşivdekiler hariç).
--    published_at yalnızca yayınlamada değişir (sıra / arşiv değişikliği saymaz): içeriğin son değiştiği tarih.
--    Eski bir sayfa yanlış demek değildir; "gözden geçirilsin mi?" göstergesidir.
select
  count(*) filter (where published_at < now() - interval '90 days') as guncellenmemis_90_gun,
  count(*)                                                          as yayindaki_sayfa
from public.wiki_pages
where archived_at is null;

-- 4) Kategori başına yayındaki sayfa sayısı (arşivdekiler hariç).
select
  category,
  count(*) as sayfa
from public.wiki_pages
where archived_at is null
group by category
order by category;
