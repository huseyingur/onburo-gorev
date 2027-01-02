-- v89: link ekleme yetkisi, belge deposu, ürün denetim kaydı, eksi giriş, talep iptalinde görev, şablon linki
\i test/sql/envanter_kur.sql
alter table tasks add column completed_at timestamptz;
create function public.test_damga() returns trigger language plpgsql as $$
begin
  if new.status <> 'done' then new.completed_at := null;
  elsif tg_op = 'INSERT' or old.status is distinct from 'done' then new.completed_at := now(); end if;
  return new;
end $$;
create trigger tasks_stamp before insert or update on tasks for each row execute function test_damga();
alter table tasks enable row level security;
create policy hepsi on tasks for all to authenticated using (true) with check (true);
create table task_presets (id uuid primary key default gen_random_uuid(), name text);
create table if not exists audit_log (actor uuid, actor_name text, action text, table_name text, row_id uuid, label text, details jsonb);

\! bash test/sql/kontrol_hazirla.sh /tmp/v89.sql 86 88 89
\i /tmp/v89.sql

select set_config('t.d', (now() at time zone 'Europe/Nicosia')::date::text, false);
select set_config('t.h', date_trunc('week', current_setting('t.d')::date + 1)::date::text, false);

-- Link ekleme
select tests.as_user(tests.uid('staff'));
select tests.denied('resepsiyonist linkli görev açamaz', format($$insert into tasks (title, due_date, link) values ('x', %L, 'talep')$$, current_setting('t.d')));
select tests.check('resepsiyonist linksiz görev açar', tests.affected(format($$insert into tasks (title, due_date) values ('y', %L)$$, current_setting('t.d'))), 1);
select tests.as_user(tests.uid('supervisor'));
select tests.check('yönetim linkli görev açar', tests.affected(format($$insert into tasks (title, due_date, link) values ('Depo talebi', %L, 'talep')$$, current_setting('t.d'))), 1);

-- Ürün denetim kaydı
insert into env_urun (id, ad, tur, ekipler) values ('e0000000-0000-0000-0000-000000000001', 'Bileklik', 'yogunluk', '{resepsiyon}');
select tests.reset();
select tests.check('ürün ekleme denetime yazılır', (select action || ' ' || label from audit_log where table_name = 'env_urun'), 'INSERT Bileklik');

select tests.check('belge deposu gizli', (select public from storage.buckets where id = 'envanter-belge'), false);

-- Eksi giriş / pay
create function tests.talep(giris int, pay int) returns text language sql as $$
  select format('select env_talep_ac(%L, ''haftalik'', %L, %L, %L)', current_setting('t.h'), giris, pay,
    '[{"urun_id":"e0000000-0000-0000-0000-000000000001","talep":5}]') $$;
select tests.as_user(tests.uid('supervisor'));
select tests.fails('eksi giriş Türkçe hata verir', tests.talep(-1, 0), 'P0001');
select tests.fails('eksi pay Türkçe hata verir', tests.talep(1, -1), 'P0001');

-- Talep iptali: talebin tamamladığı görev açılır, elle tamamlanan kalır
select tests.reset();
insert into tasks (title, due_date, link, status) values ('elle', current_setting('t.d')::date, 'talep', 'done');
alter table tasks disable trigger tasks_stamp;
update tasks set completed_at = now() - interval '1 hour' where title = 'elle';
alter table tasks enable trigger tasks_stamp;
select tests.as_user(tests.uid('supervisor'));
select tests.check('talep açılır', tests.affected(tests.talep(10, 0)), 1);
select tests.check('görev tamamlandı', (select status from tasks where title = 'Depo talebi'), 'done');
select tests.check('iptal', tests.affected($$select env_talep_iptal(id) from env_talep$$), 1);
select tests.check('görev yeniden açıldı', (select status from tasks where title = 'Depo talebi'), 'open');
select tests.check('elle tamamlanan kalır', (select status from tasks where title = 'elle'), 'done');

-- Belge yalnız açık talebe yüklenir
select tests.denied('talepsiz yükleme olmaz', $$insert into storage.objects (bucket_id, name) values ('envanter-belge', 'yok/1.pdf')$$);
select tests.check('talep yeniden açılır', tests.affected(tests.talep(10, 0)), 1);
select tests.check('açık talebe yükleme', tests.affected($$insert into storage.objects (bucket_id, name) select 'envanter-belge', id || '/1.pdf' from env_talep$$), 1);

-- Şablon linki
select tests.reset();
select tests.check('şablon linki saklanır', tests.affected($$insert into task_presets (name, link) values ('a', 'talep')$$), 1);
select tests.fails('bilinmeyen şablon linki', $$insert into task_presets (name, link) values ('a', 'x')$$, '23514');

-- Bellteam ürün, talep ve sayımı doğrudan değiştiremez / silemez
insert into profiles (id, full_name, role, user_group) values ('aaaaaaaa-0000-0000-0000-000000000016', 'Bell Yetki', 'receptionist', 'bellboy') on conflict (id) do nothing;
create temp table once_say as select (select count(*) from env_urun) u, (select count(*) from env_talep) t, (select ad from env_urun limit 1) ad;
select tests.as_user('aaaaaaaa-0000-0000-0000-000000000016');
do $$ declare q text; begin
  foreach q in array array['update env_urun set ad = ''x''', 'delete from env_urun', 'update env_talep set teslim_at = now()',
      'delete from env_talep', 'delete from env_talep_satir', 'delete from env_sayim', 'update env_sayim_satir set adet = 0'] loop
    begin execute q; exception when insufficient_privilege then null; end;
  end loop;
end $$;
select tests.reset();
select tests.check('bellteam hiçbir şeyi değiştiremedi',
  (select (select count(*) from env_urun) = u and (select count(*) from env_talep) = t and exists (select 1 from env_urun e where e.ad = o.ad)
     and not exists (select 1 from env_talep where teslim_at is not null) from once_say o), true);
