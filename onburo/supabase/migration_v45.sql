-- v45: Vardiya devir notları departman bazında (Resepsiyon / Rezidans / Bell & Buggy).
-- Supabase > SQL Editor'de bir kez çalıştırın. Kodu yayınlamadan ÖNCE çalıştırılmalı
-- (yeni kod handover_notes.department sütununu okur ve yazar).
begin;

-- Kullanıcının departmanı; lib/util.js içindeki TEAMS ile aynı eşleme. Yönetim için varsayılan: resepsiyon
create function my_team() returns text language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
      when user_group = 'rezidans' then 'rezidans'
      when user_group in ('bellboy','bellcaptain','buggy') then 'bellboy_buggy'
      else 'resepsiyon' end
    from profiles where id = auth.uid()), 'resepsiyon') $$;
revoke execute on function my_team() from public, anon;
grant execute on function my_team() to authenticated, service_role;

alter table handover_notes add column department text not null default 'resepsiyon'
  check (department in ('resepsiyon','rezidans','bellboy_buggy'));

-- Eski notlar, yazan kişinin şimdiki grubuna göre dağıtılır (diğerleri resepsiyonda kalır)
update handover_notes n set department = case when p.user_group = 'rezidans' then 'rezidans' else 'bellboy_buggy' end
  from profiles p where p.id = n.created_by and p.user_group in ('rezidans','bellboy','bellcaptain','buggy');

alter table handover_notes alter column department set default my_team();
create index on handover_notes (department, created_at desc);

-- Yönetici / Manager / Süpervizör hepsini, diğerleri yalnızca kendi departmanını görür, ekler, siler
drop policy "notes_read" on handover_notes;
drop policy "notes_insert" on handover_notes;
drop policy "notes_delete" on handover_notes;
create policy "notes_read" on handover_notes for select to authenticated
  using (my_role() in ('admin','supervisor') or (my_role() is not null and department = my_team()));
create policy "notes_insert" on handover_notes for insert to authenticated
  with check (created_by = auth.uid()
    and (my_role() in ('admin','supervisor') or (my_role() is not null and department = my_team())));
create policy "notes_delete" on handover_notes for delete to authenticated
  using (my_role() in ('admin','supervisor')
    or (my_role() is not null and created_by = auth.uid() and department = my_team()));

commit;
