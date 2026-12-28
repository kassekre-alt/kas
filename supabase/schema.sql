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

create or replace function public.current_user_is_admin()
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
using (id = auth.uid() or public.current_user_is_admin());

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
