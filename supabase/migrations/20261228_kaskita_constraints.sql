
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
