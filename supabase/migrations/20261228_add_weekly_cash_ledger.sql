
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
