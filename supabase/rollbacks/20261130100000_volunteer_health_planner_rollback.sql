-- Rollback for 20261130100000_volunteer_health_planner.sql
-- The planner goes back to help seekers only. Volunteers' reminders stay in
-- the table but are no longer visible to them.

create or replace function public.is_maak_help_seeker()
returns boolean
language sql stable security definer set search_path to 'public', 'pg_temp' as $$
  select public.is_maak_active()
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.role = 'help_seeker'
    );
$$;

drop policy if exists "personal_reminders_select_own" on public.personal_reminders;
create policy "personal_reminders_select_own" on public.personal_reminders
  for select to authenticated
  using (user_id = auth.uid() and public.is_maak_help_seeker());

drop policy if exists "personal_reminders_insert_own" on public.personal_reminders;
create policy "personal_reminders_insert_own" on public.personal_reminders
  for insert to authenticated
  with check (user_id = auth.uid() and public.is_maak_help_seeker());

drop policy if exists "personal_reminders_update_own" on public.personal_reminders;
create policy "personal_reminders_update_own" on public.personal_reminders
  for update to authenticated
  using (user_id = auth.uid() and public.is_maak_help_seeker())
  with check (user_id = auth.uid() and public.is_maak_help_seeker());

drop policy if exists "personal_reminders_delete_own" on public.personal_reminders;
create policy "personal_reminders_delete_own" on public.personal_reminders
  for delete to authenticated
  using (user_id = auth.uid() and public.is_maak_help_seeker());

drop function if exists public.can_use_maak_health_planner();

notify pgrst, 'reload schema';
