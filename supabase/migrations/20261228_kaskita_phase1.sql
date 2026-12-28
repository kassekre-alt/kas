
-- KasKita phase 1: receipts, configurable fees, announcements and audit logs.
alter table public.payments
  add column if not exists proof_path text,
  add column if not exists rejection_note text;
alter table public.payments drop constraint if exists payments_period_first_day;
alter table public.payments add constraint payments_period_first_day check (extract(day from period)=1);

create table if not exists public.app_settings (
 setting_key text primary key,
 setting_value jsonb not null,
 updated_by uuid references auth.users(id),
 updated_at timestamptz not null default now()
);
alter table public.app_settings enable row level security;
revoke all on public.app_settings from anon,authenticated;
grant select,insert,update on public.app_settings to authenticated;
drop policy if exists "authenticated read app settings" on public.app_settings;
create policy "authenticated read app settings" on public.app_settings for select to authenticated using(true);
drop policy if exists "admin manage app settings" on public.app_settings;
create policy "admin manage app settings" on public.app_settings for all to authenticated
using(private.current_user_is_admin()) with check(private.current_user_is_admin());
insert into public.app_settings(setting_key,setting_value) values('monthly_fee','{"amount":25000}'::jsonb)
on conflict(setting_key) do nothing;

create table if not exists public.announcements (
 id uuid primary key default gen_random_uuid(),
 title text not null check(length(trim(title)) between 1 and 120),
 body text not null check(length(trim(body)) between 1 and 1000),
 is_published boolean not null default true,
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
alter table public.announcements enable row level security;
revoke all on public.announcements from anon,authenticated;
grant select,insert,update,delete on public.announcements to authenticated;
drop policy if exists "members read published announcements" on public.announcements;
create policy "members read published announcements" on public.announcements for select to authenticated
using(is_published or private.current_user_is_admin());
drop policy if exists "admin manage announcements" on public.announcements;
create policy "admin manage announcements" on public.announcements for all to authenticated
using(private.current_user_is_admin()) with check(private.current_user_is_admin());

create table if not exists public.activity_logs (
 id bigint generated always as identity primary key,
 actor_id uuid references auth.users(id),
 action text not null,
 entity_type text not null,
 entity_id text,
 details jsonb not null default '{}'::jsonb,
 created_at timestamptz not null default now()
);
alter table public.activity_logs enable row level security;
revoke all on public.activity_logs from anon,authenticated;
grant select on public.activity_logs to authenticated;
drop policy if exists "admin read activity logs" on public.activity_logs;
create policy "admin read activity logs" on public.activity_logs for select to authenticated using(private.current_user_is_admin());
drop policy if exists "authenticated insert own activity log" on public.activity_logs;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('payment-proofs','payment-proofs',false,5242880,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set public=false,file_size_limit=5242880,allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists "read own or admin payment proofs" on storage.objects;
create policy "read own or admin payment proofs" on storage.objects for select to authenticated
using(bucket_id='payment-proofs' and (private.current_user_is_admin() or exists(
 select 1 from public.members m where m.id::text=split_part(name,'/',1) and m.user_id=(select auth.uid())
)));
drop policy if exists "upload own or admin payment proofs" on storage.objects;
create policy "upload own or admin payment proofs" on storage.objects for insert to authenticated
with check(bucket_id='payment-proofs' and (private.current_user_is_admin() or exists(
 select 1 from public.members m where m.id::text=split_part(name,'/',1) and m.user_id=(select auth.uid())
)));
drop policy if exists "admin delete payment proofs" on storage.objects;
create policy "admin delete payment proofs" on storage.objects for delete to authenticated
using(bucket_id='payment-proofs' and private.current_user_is_admin());
drop policy if exists "delete unlinked own payment proofs" on storage.objects;
create policy "delete unlinked own payment proofs" on storage.objects for delete to authenticated
using(bucket_id='payment-proofs' and exists(
 select 1 from public.members m where m.id::text=split_part(name,'/',1) and m.user_id=(select auth.uid())
) and not exists(select 1 from public.payments p where p.proof_path=name));

drop policy if exists "member resubmit rejected payment" on public.payments;
create policy "member resubmit rejected payment" on public.payments for update to authenticated
using(status='rejected' and exists(select 1 from public.members m where m.id=payments.member_id and m.user_id=(select auth.uid())))
with check(status='pending' and verified_at is null and verified_by is null and exists(
 select 1 from public.members m where m.id=payments.member_id and m.user_id=(select auth.uid())
));
drop policy if exists "member or admin submit payment" on public.payments;
create policy "member or admin submit payment" on public.payments for insert to authenticated
with check(status='pending' and verified_at is null and verified_by is null and
 (private.current_user_is_admin() or (
  amount=(select (setting_value->>'amount')::bigint from public.app_settings where setting_key='monthly_fee')
  and exists(select 1 from public.members m where m.id=payments.member_id and m.user_id=(select auth.uid()))
 )));

create index if not exists payments_member_period_idx on public.payments(member_id,period);
create index if not exists activity_logs_created_at_idx on public.activity_logs(created_at desc);
create index if not exists announcements_published_idx on public.announcements(is_published,created_at desc);

create or replace function public.write_kaskita_activity_log()
returns trigger language plpgsql security definer set search_path=public as $$
declare v_action text; v_entity text; v_id text; v_details jsonb:='{}'::jsonb;
begin
 v_entity:=tg_table_name;
 if tg_op='INSERT' then
  v_action:=tg_table_name||'_created'; v_id:=coalesce(to_jsonb(new)->>'id','');
  if tg_table_name='payments' then v_details:=jsonb_build_object('member_id',new.member_id,'period',new.period,'amount',new.amount,'status',new.status);
  elsif tg_table_name='cash_entries' then v_details:=jsonb_build_object('description',new.description,'income',new.income,'expense',new.expense);
  elsif tg_table_name='announcements' then v_details:=jsonb_build_object('title',new.title);
  elsif tg_table_name='members' then v_details:=jsonb_build_object('full_name',new.full_name); end if;
 elsif tg_op='UPDATE' then
  v_id:=coalesce(to_jsonb(new)->>'id','');
  if tg_table_name='payments' and old.status is distinct from new.status then
   v_action:='payment_status_changed'; v_details:=jsonb_build_object('from',old.status,'to',new.status,'member_id',new.member_id,'period',new.period,'rejection_note',new.rejection_note);
  elsif tg_table_name='app_settings' then
   v_action:='setting_updated'; v_id:=new.setting_key; v_details:=jsonb_build_object('setting_key',new.setting_key,'setting_value',new.setting_value);
  else v_action:=tg_table_name||'_updated'; end if;
 elsif tg_op='DELETE' then v_action:=tg_table_name||'_deleted'; v_id:=coalesce(to_jsonb(old)->>'id',''); end if;
 insert into public.activity_logs(actor_id,action,entity_type,entity_id,details) values(auth.uid(),v_action,v_entity,v_id,v_details);
 return null;
end; $$;
drop trigger if exists audit_payments on public.payments;
create trigger audit_payments after insert or update or delete on public.payments for each row execute function public.write_kaskita_activity_log();
drop trigger if exists audit_members on public.members;
create trigger audit_members after insert or update or delete on public.members for each row execute function public.write_kaskita_activity_log();
drop trigger if exists audit_cash_entries on public.cash_entries;
create trigger audit_cash_entries after insert or update or delete on public.cash_entries for each row execute function public.write_kaskita_activity_log();
drop trigger if exists audit_announcements on public.announcements;
create trigger audit_announcements after insert or update or delete on public.announcements for each row execute function public.write_kaskita_activity_log();
drop trigger if exists audit_app_settings on public.app_settings;
create trigger audit_app_settings after insert or update or delete on public.app_settings for each row execute function public.write_kaskita_activity_log();
