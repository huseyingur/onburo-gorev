-- v57: acente bazlı, çoklu PMS kodlu oda tipi eşleştirmesi
create table public.checkin_room_map (
  acente text not null default '', voucher_key text not null, label text not null, pms_codes text[] not null,
  primary key (acente, voucher_key));
alter table public.checkin_room_map enable row level security;
create policy crm_read on public.checkin_room_map for select to authenticated using (has_perm('checkin','view'));
create policy crm_write on public.checkin_room_map for all to authenticated using (my_role() in ('admin','supervisor')) with check (my_role() in ('admin','supervisor'));
insert into public.checkin_room_map values ('MTS Tur','SUPERIORROOM','SUPERIOR ROOM','{SFR,SFRS,STW,STRP}');
