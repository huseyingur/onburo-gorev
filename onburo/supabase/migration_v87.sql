-- v87: grup görevleri üretilirken resepsiyonist alan yasağı yeniden atlanır (v28 istisnası v60'ta düşmüştü).
-- Supabase > SQL Editor'de bir kez çalıştırın. Önce v86 çalışmış olmalı. Deploy gerekmez, sırası önemsiz.
begin;

-- v86 tanımı + app.group_gen istisnası (yalnız alan değiştirme yasağı için; diğer korumalar kalır)
create or replace function public.guard_task_update() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and my_role() is null then raise exception 'Hesap pasif.'; end if;
  -- app.group_gen: generate_group_tasks işlem süresince koyar
  if my_role() = 'receptionist' then
    if current_setting('app.group_gen', true) is distinct from '1' and (new.title is distinct from old.title or new.description is distinct from old.description
       or new.category_id is distinct from old.category_id or new.shift is distinct from old.shift
       or new.assignee is distinct from old.assignee or new.due_date is distinct from old.due_date
       or new.due_at is distinct from old.due_at or new.template_id is distinct from old.template_id
       or new.kind is distinct from old.kind or new.group_id is distinct from old.group_id
       or new.rule_id is distinct from old.rule_id or new.allowed_groups is distinct from old.allowed_groups
       or new.link is distinct from old.link) then
      raise exception 'Resepsiyonistler görev bilgilerini değiştiremez.';
    end if;
    if old.status = 'cancelled' and new.status is distinct from old.status then
      raise exception 'İptal edilen görevi yalnızca yönetici veya süpervizör yeniden açabilir.';
    end if;
  end if;
  if new.status = 'done' and old.status is distinct from 'done' then
    if auth.uid() is not null and not can_do(auth.uid(), new.allowed_groups) then
      raise exception 'Bu görevi grubunuz yapamaz; siz tamamlayamazsınız.';
    end if;
    if exists (select 1 from task_items i where i.task_id = new.id and not i.done) then
      raise exception 'Önce tüm alt maddeler tamamlanmalı.';
    end if;
  end if;
  if new.kind = 'cash_handover' and new.status = 'done' and old.status is distinct from 'done'
     and not exists (select 1 from cash_handovers h where h.task_id = new.id) then
    raise exception 'Kasa devri için devreden, alan ve kasa raporu girilmeli.';
  end if;
  return new;
end $$;

commit;
