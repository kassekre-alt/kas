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
