-- v77: Vardiya kontrollerinde elle silme kapatılır; üç kontrol türü için ortak iptal (sebep zorunlu).
-- Sıra: önce bu SQL (Supabase > SQL Editor, bir kez), hemen ardından deploy. v73 ve v76'dan sonra.

begin;

drop policy if exists cr_del on public.checkin_reports;
drop policy if exists kbs_del on public.kb_sessions;
drop policy if exists ebs_del on public.eb_sessions;
revoke delete on public.checkin_reports, public.kb_sessions, public.eb_sessions from authenticated;

alter table public.checkin_reports drop constraint if exists checkin_reports_status_check;
alter table public.checkin_reports add constraint checkin_reports_status_check
  check (status in ('taslak','acik','bekliyor','onaylandi','geri','iptal'));

create or replace function public.kontrol_iptal(p_tur text, p_id uuid, p_not text) returns void
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if coalesce(my_role(),'') not in ('admin','supervisor') then raise exception 'Kontrolü yalnızca yönetici, manager veya süpervizör iptal edebilir.'; end if;
  if btrim(coalesce(p_not,'')) = '' then raise exception 'İptal sebebini yazın.'; end if;
  if p_tur = 'kayit' then
    update kb_sessions set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
      where id = p_id and status in ('acik','geri');
  elsif p_tur = 'eksik' then
    update eb_sessions set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
      where id = p_id and status in ('acik','geri');
  elsif p_tur = 'voucher' then
    update checkin_reports set status = 'iptal', decided_by = auth.uid(), decided_at = now(), durum_notu = btrim(p_not)
      where id = p_id and status in ('taslak','acik','geri');
  end if;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'Yalnızca açık veya geri gönderilmiş kontrol iptal edilebilir.'; end if;
end $$;
revoke execute on function public.kontrol_iptal(text,uuid,text) from public, anon;
grant execute on function public.kontrol_iptal(text,uuid,text) to authenticated;

commit;
