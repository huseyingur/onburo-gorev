-- v76: Ekran hatası kaydı (app_errors). Kullanıcılar yazar, yalnızca Yönetici / Manager okur.
-- Sıra: önce bu SQL, sonra deploy.

begin;
create table if not exists public.app_errors (
  id bigserial primary key,
  at timestamptz not null default now(),
  user_id uuid default auth.uid() references public.profiles(id) on delete set null,
  page text not null default '' check (length(page) <= 200),
  message text not null check (length(message) <= 500),
  stack text not null default '' check (length(stack) <= 4000)
);
create index if not exists app_errors_at_idx on public.app_errors (at desc);

alter table public.app_errors enable row level security;
revoke all on public.app_errors from public, anon, authenticated;
-- Kullanıcı yalnızca bu üç sütunu yazar; at ve user_id veritabanından gelir
grant insert (page, message, stack) on public.app_errors to authenticated;
grant select on public.app_errors to authenticated;
grant all on public.app_errors to service_role;
grant usage on sequence public.app_errors_id_seq to authenticated, service_role;

drop policy if exists app_errors_insert on public.app_errors;
create policy app_errors_insert on public.app_errors for insert to authenticated with check (user_id = (select auth.uid()));
drop policy if exists app_errors_read on public.app_errors;
create policy app_errors_read on public.app_errors for select to authenticated using ((select my_role()) = 'admin');

commit;
