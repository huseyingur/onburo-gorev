-- v58: Bilgi Merkezi (wiki) — sayfalar, taslaklar, sürüm geçmişi, bildirimler ve fotoğraf deposu.
-- Supabase > SQL Editor'de bir kez çalıştırın. Kodu yayınlamadan ÖNCE çalıştırın (uygulama bu tablolara dayanır).
begin;

-- Blok doğrulaması. Aynı kurallar lib/wiki/blocks.js içinde de var (validateBlocks); ikisi test/fixtures/wiki-blocks.json
-- örnekleriyle birlikte sınanır, birini değiştirirseniz ötekini de değiştirin.
--  * Uzunluk Unicode kod noktasıyla sayılır (char_length = JS'te Array.from(s).length).
--  * Metinler boş olamaz; fazladan anahtarlar yok sayılır.
--  * Video: yalnızca https:// (büyük/küçük harf fark etmez); alan adı yalnızca ASCII harf, rakam, . : _ -;
--    kalan kısım yalnızca yazdırılabilir ASCII (boşluk ve kullanıcı:parola@ yok). `\s` bilerek kullanılmadı: PostgreSQL'de yerel ayara bağlıdır.
--  * Resim yolu: küçük harfli <uuid>.jpg (büyük/küçük harf duyarlı).
create function public.wiki_valid_blocks(b jsonb) returns boolean
language sql immutable set search_path = public as $$
  select case
    when b is null or jsonb_typeof(b) <> 'array' then false
    when jsonb_array_length(b) > 100 then false
    else coalesce((
      select bool_and(coalesce(
        case when jsonb_typeof(e) <> 'object' then false
        else case e ->> 'type'
          when 'text' then jsonb_typeof(e -> 'text') = 'string' and char_length(e ->> 'text') between 1 and 5000
          when 'warning' then jsonb_typeof(e -> 'text') = 'string' and char_length(e ->> 'text') between 1 and 5000
          when 'heading' then jsonb_typeof(e -> 'text') = 'string' and char_length(e ->> 'text') between 1 and 120
          when 'steps' then
            case when jsonb_typeof(e -> 'items') = 'array' and jsonb_array_length(e -> 'items') between 1 and 30
              then coalesce((select bool_and(coalesce(jsonb_typeof(i) = 'string' and char_length(i #>> '{}') between 1 and 500, false))
                             from jsonb_array_elements(e -> 'items') i), false)
              else false end
          when 'image' then
            jsonb_typeof(e -> 'path') = 'string'
            and (e ->> 'path') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jpg$'
            and (e -> 'caption' is null or (jsonb_typeof(e -> 'caption') = 'string' and char_length(e ->> 'caption') <= 200))
          when 'video' then
            jsonb_typeof(e -> 'url') = 'string'
            and char_length(e ->> 'url') <= 500
            and (e ->> 'url') ~* '^https://[a-z0-9.:_-]+([/?#][!-~]*)?$'
          else false
        end end, false))
      from jsonb_array_elements(b) e
    ), true)
  end $$;

commit;
