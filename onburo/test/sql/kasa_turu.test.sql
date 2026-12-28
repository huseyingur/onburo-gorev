-- v80: "Kasa devri" görev türü kaldırıldı: tekrarlayan görevleri durur, açık görevleri iptal edilir, geçmiş kalır
select tests.reset();
create table templates (id int primary key, kind text not null default 'normal', active boolean not null default true);
create table tasks (id int primary key, kind text not null default 'normal', status text not null default 'open', cancel_reason text, cancelled_at timestamptz);
insert into templates values (1, 'cash_handover', true), (2, 'normal', true);
insert into tasks (id, kind, status) values (1, 'cash_handover', 'open'), (2, 'cash_handover', 'done'), (3, 'normal', 'open');
\! sed '/^begin;[[:space:]]*$/d; /^commit;[[:space:]]*$/d' supabase/migration_v80.sql > /tmp/kasa_turu.sql
\i /tmp/kasa_turu.sql
select tests.check('kasa devri tekrarlayan görevi durur', (select string_agg(id || ':' || active, ',' order by id) from templates), '1:false,2:true');
select tests.check('yalnızca açık kasa devri görevi iptal edilir', (select string_agg(id || ':' || status, ',' order by id) from tasks), '1:cancelled,2:done,3:open');
select tests.check('iptal sebebi ve zamanı yazılır', (select cancel_reason = 'Kasa devri görev türü artık kullanılmıyor' and cancelled_at is not null from tasks where id = 1), true);
