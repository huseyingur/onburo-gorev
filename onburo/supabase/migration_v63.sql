-- v63: Kort grubu görev yapamaz / görev atanamaz (v60'ın group_ok fonksiyonu). v62'den sonra, kodu yayınlamadan ÖNCE bir kez çalıştırın.
begin;
create or replace function group_ok(p_group text, p_role text, p_groups text[]) returns boolean language sql immutable as $$
  select p_group is distinct from 'kort'
     and (coalesce(cardinality(p_groups), 0) = 0 or p_role in ('admin', 'supervisor') or p_group = any (p_groups)) $$;
commit;
