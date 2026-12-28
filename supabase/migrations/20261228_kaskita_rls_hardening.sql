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
