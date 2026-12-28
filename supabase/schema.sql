-- KasKita database schema for Supabase
-- Run this entire file in Supabase SQL Editor.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  role text not null default 'member' check (role in ('admin','member')),
  created_at timestamptz not null default now()
);

create table if not exists public.members (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique references auth.users(id) on delete set null,
  full_name text not null,
  contact text not null default '',
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members(id) on delete restrict,
  period date not null,
  amount bigint not null check (amount > 0),
  method text not null check (method in ('transfer','cash','ewallet')),
  reference_note text not null default '',
  status text not null default 'pending' check (status in ('pending','paid','rejected')),
  submitted_at timestamptz not null default now(),
  verified_at timestamptz,
  verified_by uuid references auth.users(id),
  unique(member_id, period)
);

create index if not exists payments_period_idx on public.payments(period);
create index if not exists payments_status_idx on public.payments(status);
create index if not exists members_name_idx on public.members using btree(full_name);

create schema if not exists private;
create or replace function private.current_user_is_admin()
returns boolean language sql stable security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin'
  );
$$;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, full_name, role)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email, '@', 1)), 'member')
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

alter table public.profiles enable row level security;
alter table public.members enable row level security;
alter table public.payments enable row level security;

drop policy if exists "profile read self or admin" on public.profiles;
create policy "profile read self or admin" on public.profiles
for select to authenticated
using (id = auth.uid() or private.current_user_is_admin());

drop policy if exists "admin update profiles" on public.profiles;
create policy "admin update profiles" on public.profiles
for update to authenticated
using (public.current_user_is_admin())
with check (public.current_user_is_admin());

drop policy if exists "authenticated roster read" on public.members;
create policy "authenticated roster read" on public.members
for select to authenticated using (true);

drop policy if exists "admin manage members" on public.members;
create policy "admin manage members" on public.members
for all to authenticated
using (public.current_user_is_admin())
with check (public.current_user_is_admin());

drop policy if exists "authenticated payment status read" on public.payments;
create policy "authenticated payment status read" on public.payments
for select to authenticated using (true);

drop policy if exists "member submit own payment" on public.payments;
drop policy if exists "member or admin submit payment" on public.payments;
create policy "member or admin submit payment" on public.payments
for insert to authenticated
with check (
  status = 'pending'
  and verified_at is null
  and verified_by is null
  and (
    public.current_user_is_admin()
    or exists (
      select 1 from public.members m
      where m.id = member_id and m.user_id = auth.uid()
    )
  )
);
drop policy if exists "admin verify payments" on public.payments;
create policy "admin verify payments" on public.payments
for update to authenticated
using (public.current_user_is_admin())
with check (public.current_user_is_admin());

-- IMPORTANT: create the first admin account through Supabase Auth first,
-- then run this once with that account's UUID:
-- update public.profiles set role = 'admin' where id = 'YOUR_AUTH_USER_UUID';


-- Buku kas mingguan (readable by authenticated members; writable by admins only)
create table if not exists public.cash_entries (
  id uuid primary key default gen_random_uuid(),
  entry_date date not null default current_date,
  description text not null,
  category text not null default 'Umum',
  income numeric(14,2) not null default 0 check (income >= 0),
  expense numeric(14,2) not null default 0 check (expense >= 0),
  notes text,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint cash_entries_nonzero_amount check (income > 0 or expense > 0)
);
alter table public.cash_entries enable row level security;
revoke all on table public.cash_entries from anon, authenticated;
grant select, insert, update, delete on table public.cash_entries to authenticated;
drop policy if exists "authenticated read cash entries" on public.cash_entries;
create policy "authenticated read cash entries" on public.cash_entries
for select to authenticated using (true);
drop policy if exists "admin insert cash entries" on public.cash_entries;
create policy "admin insert cash entries" on public.cash_entries
for insert to authenticated with check (private.current_user_is_admin() and created_by = (select auth.uid()));
drop policy if exists "admin update cash entries" on public.cash_entries;
create policy "admin update cash entries" on public.cash_entries
for update to authenticated using (private.current_user_is_admin())
with check (private.current_user_is_admin());
drop policy if exists "admin delete cash entries" on public.cash_entries;
create policy "admin delete cash entries" on public.cash_entries
for delete to authenticated using (private.current_user_is_admin());
grant usage on schema private to authenticated;
grant execute on function private.current_user_is_admin() to authenticated;

-- KasKita phase 1 additions. Kept inline so a fresh project can be set up from this file.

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

-- Additional integrity constraints and resubmission checks.

do $$ begin
 if not exists(select 1 from pg_constraint where conname='cash_entries_one_direction' and conrelid='public.cash_entries'::regclass) then
  alter table public.cash_entries add constraint cash_entries_one_direction check (income=0 or expense=0);
 end if;
end $$;
drop policy if exists "member resubmit rejected payment" on public.payments;
create policy "member resubmit rejected payment" on public.payments for update to authenticated
using(status='rejected' and exists(select 1 from public.members m where m.id=payments.member_id and m.user_id=(select auth.uid())))
with check(status='pending' and verified_at is null and verified_by is null
 and amount=(select (setting_value->>'amount')::bigint from public.app_settings where setting_key='monthly_fee')
 and exists(select 1 from public.members m where m.id=payments.member_id and m.user_id=(select auth.uid())));

-- Final RLS/RPC hardening
-- Reduce exposed RPC surface and avoid overlapping permissive RLS policies.
revoke all on function public.write_kaskita_activity_log() from public, anon, authenticated;

drop policy if exists "admin manage app settings" on public.app_settings;
drop policy if exists "admin insert app settings" on public.app_settings;
drop policy if exists "admin update app settings" on public.app_settings;
create policy "admin insert app settings" on public.app_settings for insert to authenticated
with check(private.current_user_is_admin());
create policy "admin update app settings" on public.app_settings for update to authenticated
using(private.current_user_is_admin()) with check(private.current_user_is_admin());

drop policy if exists "admin manage announcements" on public.announcements;
drop policy if exists "admin insert announcements" on public.announcements;
drop policy if exists "admin update announcements" on public.announcements;
drop policy if exists "admin delete announcements" on public.announcements;
create policy "admin insert announcements" on public.announcements for insert to authenticated
with check(private.current_user_is_admin() and created_by=(select auth.uid()));
create policy "admin update announcements" on public.announcements for update to authenticated
using(private.current_user_is_admin()) with check(private.current_user_is_admin());
create policy "admin delete announcements" on public.announcements for delete to authenticated
using(private.current_user_is_admin());

drop policy if exists "admin verify payments" on public.payments;
drop policy if exists "member resubmit rejected payment" on public.payments;
drop policy if exists "admin or member payment update" on public.payments;
create policy "admin or member payment update" on public.payments for update to authenticated
using(private.current_user_is_admin() or (status='rejected' and exists(
 select 1 from public.members m where m.id=payments.member_id and m.user_id=(select auth.uid())
)))
with check(private.current_user_is_admin() or (
 status='pending' and verified_at is null and verified_by is null
 and amount=(select (setting_value->>'amount')::bigint from public.app_settings where setting_key='monthly_fee')
 and exists(select 1 from public.members m where m.id=payments.member_id and m.user_id=(select auth.uid()))
));

-- Prevent member accounts from changing the member or month on a rejected claim.
create or replace function public.guard_kaskita_payment_update()
returns trigger language plpgsql security definer set search_path=public as $$
begin
 if not private.current_user_is_admin() and
   (new.member_id is distinct from old.member_id or new.period is distinct from old.period) then
  raise exception 'Member and payment period cannot be changed by a member.';
 end if;
 return new;
end;
$$;
revoke all on function public.guard_kaskita_payment_update() from public,anon,authenticated;
drop trigger if exists guard_payment_identity on public.payments;
create trigger guard_payment_identity before update on public.payments
for each row execute function public.guard_kaskita_payment_update();
