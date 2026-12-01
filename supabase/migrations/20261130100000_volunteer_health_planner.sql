-- My health planner for volunteers
--
-- The planner (personal_reminders) was limited to help seekers: its four
-- policies and its functions (recurrence, deletion, monthly) all check
-- is_maak_help_seeker(). Approved volunteers now get the planner too.
--
--  * can_use_maak_health_planner(): an active (not blocked) help seeker, or an
--    active volunteer whose application is approved. Same rule as
--    can_comment_on_articles().
--  * The four policies on personal_reminders use it.
--  * is_maak_help_seeker() was only used by the planner. It now returns the
--    same answer, so the planner functions from 20261128130000, 140000 and
--    150000 allow volunteers without being rewritten here. Its name is kept
--    so those functions keep compiling; nothing else uses it.
--
-- Each member still only sees and changes their own reminders
-- (user_id = auth.uid()). Repeatable.

create or replace function public.can_use_maak_health_planner()
returns boolean
language sql stable security definer set search_path to 'public', 'pg_temp' as $$
  select public.is_maak_active()
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid()
        and (
          p.role = 'help_seeker'
          or (p.role = 'volunteer' and exists (
                select 1 from public.volunteer_profiles v
                where v.user_id = p.id and v.status = 'approved'))
        )
    );
$$;
revoke all on function public.can_use_maak_health_planner() from public, anon;
grant execute on function public.can_use_maak_health_planner() to authenticated;

-- Kept for the planner functions that call it (see above).
create or replace function public.is_maak_help_seeker()
returns boolean
language sql stable security definer set search_path to 'public', 'pg_temp' as $$
  select public.can_use_maak_health_planner();
$$;
revoke all on function public.is_maak_help_seeker() from public;
grant execute on function public.is_maak_help_seeker() to authenticated;

drop policy if exists "personal_reminders_select_own" on public.personal_reminders;
create policy "personal_reminders_select_own" on public.personal_reminders
  for select to authenticated
  using (user_id = auth.uid() and public.can_use_maak_health_planner());

drop policy if exists "personal_reminders_insert_own" on public.personal_reminders;
create policy "personal_reminders_insert_own" on public.personal_reminders
  for insert to authenticated
  with check (user_id = auth.uid() and public.can_use_maak_health_planner());

drop policy if exists "personal_reminders_update_own" on public.personal_reminders;
create policy "personal_reminders_update_own" on public.personal_reminders
  for update to authenticated
  using (user_id = auth.uid() and public.can_use_maak_health_planner())
  with check (user_id = auth.uid() and public.can_use_maak_health_planner());

drop policy if exists "personal_reminders_delete_own" on public.personal_reminders;
create policy "personal_reminders_delete_own" on public.personal_reminders
  for delete to authenticated
  using (user_id = auth.uid() and public.can_use_maak_health_planner());

notify pgrst, 'reload schema';
