-- v82: Voucher kontrolü oturum gibi çalışır (kayıt hemen, dosya yeniden yüklenebilir); açık kalan satır için sebep zorunlu.
-- Sıra: önce bu SQL, HEMEN ardından deploy (eski ekran bu dosyadan sonra voucher raporu kaydedemez). v81'den sonra.

begin;

update public.checkin_reports set status = 'acik' where status = 'taslak';
alter table public.checkin_reports alter column status set default 'acik';
alter table public.checkin_reports drop constraint if exists checkin_reports_status_check;
alter table public.checkin_reports add constraint checkin_reports_status_check
  check (status in ('acik','bekliyor','onaylandi','geri','iptal'));

-- Rapor ve satırlar yalnızca voucher_kaydet ile yazılır (tek işlem)
drop policy if exists cr_add on public.checkin_reports;
drop policy if exists crr_add on public.checkin_report_rows;
revoke insert on public.checkin_reports, public.checkin_report_rows from authenticated;

drop policy if exists crr_upd on public.checkin_report_rows;
create policy crr_upd on public.checkin_report_rows for update to authenticated
  using ((select has_perm('checkin','edit')) and exists (select 1 from public.checkin_reports r where r.id = report_id and r.status in ('acik','geri')))
  with check ((select has_perm('checkin','edit')));

create or replace function public.voucher_kaydet(p_id uuid, p_tarih date, p_ozet jsonb, p_rows jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid := p_id; v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if v_id is null then
    insert into checkin_reports (created_by, kontrol_tarihi, ozet) values (auth.uid(), p_tarih, coalesce(p_ozet, '{}')) returning id into v_id;
  else
    select created_by, status into v_owner, v_status from checkin_reports where id = v_id for update;
    if v_owner is null then raise exception 'Kayıt bulunamadı.'; end if;
    if v_owner <> auth.uid() and my_role() not in ('admin','supervisor') then raise exception 'Yalnızca kendi kaydınızı değiştirebilirsiniz.'; end if;
    if v_status not in ('acik','geri') then raise exception 'Bu rapor artık değiştirilemez.'; end if;
    update checkin_reports set kontrol_tarihi = p_tarih, ozet = coalesce(p_ozet, '{}') where id = v_id;
    delete from checkin_report_rows where report_id = v_id;
  end if;
  insert into checkin_report_rows (report_id, sira, durum, kind, oda_no, acenta, voucher_no, misafirler, farklar, detay, takip_durumu, note)
    select v_id, coalesce(x.sira, 0), x.durum, coalesce(x.kind, 'match'), coalesce(x.oda_no, ''), coalesce(x.acenta, ''), coalesce(x.voucher_no, ''),
      coalesce(x.misafirler, ''), coalesce(x.farklar, '[]'), coalesce(x.detay, '{}'), x.takip_durumu, coalesce(x.note, '')
    from jsonb_to_recordset(p_rows) as x(sira int, durum text, kind text, oda_no text, acenta text, voucher_no text, misafirler text,
      farklar jsonb, detay jsonb, takip_durumu text, note text);
  return v_id;
end $$;
revoke execute on function public.voucher_kaydet(uuid,date,jsonb,jsonb) from public, anon;
grant execute on function public.voucher_kaydet(uuid,date,jsonb,jsonb) to authenticated;

create or replace function public.onaya_gonder(p_tur text, p_id uuid) returns void language plpgsql security definer set search_path = public as $$
declare v_owner uuid; v_status text;
begin
  if my_role() is null or not has_perm('checkin','add') then raise exception 'Bu işlem için yetkiniz yok.'; end if;
  if p_tur = 'kayit' then
    select created_by, status into v_owner, v_status from kb_sessions where id = p_id for update;
  elsif p_tur = 'eksik' then
    select created_by, status into v_owner, v_status from eb_sessions where id = p_id for update;
  elsif p_tur = 'voucher' then
    select created_by, status into v_owner, v_status from checkin_reports where id = p_id for update;
  end if;
  if v_owner is null then raise exception 'Kayıt bulunamadı.'; end if;
  if v_owner <> auth.uid() and my_role() not in ('admin','supervisor') then raise exception 'Yalnızca kendi kaydınızı onaya gönderebilirsiniz.'; end if;
  if p_tur = 'kayit' then
    if v_status not in ('acik','geri','kapali') then raise exception 'Bu oturum onaya gönderilemez.'; end if;
    if exists (select 1 from kb_entries where session_id = p_id and tur = 'istisna' and durum = 'acik') then
      raise exception 'Açık istisnalar kapatılmadan oturum bitirilemez.'; end if;
    update kb_sessions set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(), closed_by = auth.uid(), closed_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  elsif p_tur = 'eksik' then
    if v_status not in ('acik','geri') then raise exception 'Bu oturum onaya gönderilemez.'; end if;
    -- Tamamlandı işaretli HER kayıt güncel rapor doğrulamasında (guncel) yer almalı; boş, eski veya eksik guncel kabul edilmez
    if exists (select 1 from eb_entries e where e.session_id = p_id and e.tamamlandi
        and not exists (select 1 from eb_sessions s, jsonb_array_elements(coalesce(s.guncel, '[]'::jsonb)) g where s.id = p_id and g->>'key' = e.satir_key)) then
      raise exception 'Tamamlandı işaretli her kayıt için güncel rapor doğrulaması gerekli.'; end if;
    if exists (select 1 from eb_sessions s cross join lateral jsonb_array_elements(s.items) i
        left join eb_entries e on e.session_id = s.id and e.satir_key = i->>'key'
        where s.id = p_id and btrim(coalesce(e.neden,'')) = ''
          and not (coalesce(e.tamamlandi, false) and exists (select 1 from jsonb_array_elements(coalesce(s.guncel, '[]'::jsonb)) g where g->>'key' = i->>'key' and g->>'sonuc' = 'dolu'))) then
      raise exception 'Açık kalan her satır için sebep yazın.'; end if;
    update eb_sessions set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  else
    if v_status not in ('acik','geri') then raise exception 'Bu rapor onaya gönderilemez.'; end if;
    if exists (select 1 from checkin_report_rows where report_id = p_id and durum <> 'ok'
        and coalesce(takip_durumu,'') not in ('duzeltildi','onaylandi') and btrim(note) = '') then
      raise exception 'Açık kalan her satır için sebep yazın.'; end if;
    update checkin_reports set status = 'bekliyor', submitted_by = auth.uid(), submitted_at = now(),
      decided_by = null, decided_at = null, durum_notu = '' where id = p_id;
  end if;
end $$;

commit;
