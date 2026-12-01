-- Condition requests and condition management
-- Apply after 20261018_condition_reviews.sql. Repeatable.
--
--  1. Placeholder condition "Not specified" (hidden, never selectable) and
--     profiles.conditions_update_required. When an admin deletes the only
--     condition a member had, the member keeps a valid profile (the legacy
--     text columns are NOT NULL) and the app asks them to choose their
--     conditions again. Choosing any real condition clears the flag.
--  2. Admins can delete a condition: admin_condition_usage() for the
--     confirmation text, admin_delete_maak_condition() to delete. Every member
--     who had it is notified (kind 'condition_removed'). Articles about it
--     become general articles; requests linked to it keep their history.
--  3. Typing a name that is already listed (a condition's name or an alias,
--     including names an admin linked before) no longer fails with
--     "already listed": the existing condition is added instead.
--  4. Admins can change a decision on a condition request (accepted, linked
--     or rejected). The earlier decision is undone first: the member loses
--     the condition it gave them, a link's alias is removed, and a condition
--     created by "accept" is removed again if nothing else uses it.
--  5. The AI check stores a short summary, the closest existing conditions,
--     a suggested decision and an official source link
--     (record_condition_ai_review). The Edge Function review-condition-name
--     fills these; the admin still decides.

-- 1. Placeholder and "update your conditions" flag ---------------------------
alter table public.chronic_conditions add column if not exists is_placeholder boolean not null default false;
create unique index if not exists one_placeholder_condition on public.chronic_conditions(is_placeholder) where is_placeholder;
insert into public.chronic_conditions(name, is_active, is_placeholder, sort_order)
select 'Not specified', false, true, 9999
where not exists (select 1 from public.chronic_conditions where is_placeholder)
  and not exists (select 1 from public.chronic_conditions where lower(name) = 'not specified');
update public.chronic_conditions set is_placeholder = true, is_active = false
 where lower(name) = 'not specified'
   and not exists (select 1 from public.chronic_conditions where is_placeholder);

alter table public.profiles add column if not exists conditions_update_required boolean not null default false;
alter table public.profiles add column if not exists removed_condition_name text;

-- The placeholder can't be renamed, activated or turned into Other.
create or replace function public.guard_other_condition_name() returns trigger language plpgsql set search_path=public as $$
begin
 if old.is_other and (new.name is distinct from old.name or new.is_other is distinct from old.is_other) then raise exception 'reserved_condition'; end if;
 if old.is_placeholder and (new.name is distinct from old.name or new.is_active or not new.is_placeholder or new.is_other) then
  raise exception 'reserved_condition';
 end if;
 return new;
end; $$;

-- Choosing any real condition clears the prompt.
create or replace function public.clear_maak_conditions_prompt() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not exists(select 1 from chronic_conditions c where c.id=new.condition_id and c.is_placeholder) then
  update profiles set conditions_update_required=false, removed_condition_name=null
   where id=new.user_id and conditions_update_required;
  -- A real choice replaces the placeholder.
  delete from user_conditions u using chronic_conditions c
   where u.user_id=new.user_id and c.id=u.condition_id and c.is_placeholder;
 end if;
 return new;
end; $$;
drop trigger if exists maak_clear_conditions_prompt on public.user_conditions;
create trigger maak_clear_conditions_prompt after insert on public.user_conditions
 for each row execute function public.clear_maak_conditions_prompt();
revoke all on function public.clear_maak_conditions_prompt() from public, anon, authenticated;

-- The member's own conditions never include the placeholder.
create or replace function public.my_maak_conditions() returns setof jsonb
language sql stable security definer set search_path=public,pg_temp as $$
 select jsonb_build_object('id',c.id,'name',c.name,'is_active',c.is_active)
 from user_conditions u join chronic_conditions c on c.id=u.condition_id
 where u.user_id=auth.uid() and is_maak_active() and not c.is_placeholder
 order by c.sort_order,c.name;
$$;

-- 2. Deleting a condition ----------------------------------------------------
create or replace function public.admin_condition_usage(p_condition_id uuid) returns jsonb
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if not is_maak_admin() then raise exception 'not_allowed'; end if;
 return jsonb_build_object(
  'members',(select count(*) from user_conditions where condition_id=p_condition_id),
  'only_condition',(select count(*) from user_conditions u where u.condition_id=p_condition_id
     and not exists(select 1 from user_conditions o join chronic_conditions c on c.id=o.condition_id
       where o.user_id=u.user_id and o.condition_id<>p_condition_id and not c.is_placeholder and not c.is_other)),
  'articles',(select count(*) from articles where condition_id=p_condition_id));
end; $$;

create or replace function public.admin_delete_maak_condition(p_condition_id uuid) returns jsonb
language plpgsql security definer set search_path=public,pg_temp as $$
declare
 target chronic_conditions%rowtype;
 placeholder uuid;
 member record;
 remaining text;
 notified int:=0;
 prompted int:=0;
begin
 if not is_maak_admin() then raise exception 'not_allowed'; end if;
 select * into target from chronic_conditions where id=p_condition_id for update;
 if target.id is null then raise exception 'condition_not_found'; end if;
 if target.is_other or target.is_placeholder then raise exception 'reserved_condition'; end if;
 select id into placeholder from chronic_conditions where is_placeholder;

 for member in
  select u.user_id, p.role from user_conditions u join profiles p on p.id=u.user_id
  where u.condition_id=p_condition_id
  order by u.user_id
  for update of u
 loop
  delete from user_conditions where user_id=member.user_id and condition_id=p_condition_id;
  -- Another real condition left?
  select c.name into remaining from user_conditions u join chronic_conditions c on c.id=u.condition_id
   where u.user_id=member.user_id and not c.is_placeholder and not c.is_other
   order by c.is_active desc, c.sort_order, c.name limit 1;
  if remaining is null then
   -- Their only condition: keep a valid profile with the placeholder, and
   -- ask them to choose again.
   if placeholder is not null then
    insert into user_conditions(user_id,condition_id) values(member.user_id,placeholder) on conflict do nothing;
   end if;
   update profiles set conditions_update_required=true, removed_condition_name=target.name where id=member.user_id;
   remaining:='Not specified';
   prompted:=prompted+1;
   insert into notifications(user_id,title,body,kind,reference_id) values(member.user_id,
    'Please update your conditions',
    '"'||target.name||'" is no longer listed on Ma''ak. Open your profile and choose your conditions again so we can match you well.',
    'condition_removed', p_condition_id);
  else
   insert into notifications(user_id,title,body,kind,reference_id) values(member.user_id,
    'A condition was removed from your profile',
    '"'||target.name||'" is no longer listed on Ma''ak, so it was removed from your conditions. You can review them in your profile.',
    'condition_removed', p_condition_id);
  end if;
  -- Legacy single-condition columns (NOT NULL) follow.
  update help_seeker_profiles set chronic_condition=remaining where user_id=member.user_id and chronic_condition=target.name;
  update volunteer_profiles set condition_experience=remaining where user_id=member.user_id and condition_experience=target.name;
  notified:=notified+1;
 end loop;
 -- Members whose legacy text still names it, without a user_conditions row.
 update help_seeker_profiles set chronic_condition='Not specified' where chronic_condition=target.name;
 update volunteer_profiles set condition_experience='Not specified' where condition_experience=target.name;

 update articles set condition_id=null where condition_id=p_condition_id;
 update condition_review_requests set condition_id=null where condition_id=p_condition_id;
 delete from chronic_conditions where id=p_condition_id;
 return jsonb_build_object('notified',notified,'prompted',prompted);
end; $$;

-- 3. A name that is already listed adds the existing condition ---------------
create or replace function public.save_maak_profile_reviewable(
 p_full_name text,p_username text,p_role text,p_conditions text[],p_language text,
 p_description text default '',p_document text default null,p_reapply boolean default false,
 p_ai_consent boolean default false,p_other_name text default null)
returns void language plpgsql security definer set search_path=public as $$
declare me uuid:=auth.uid(); other_selected boolean; normalized text; pending_name text;
 other_name text; listed text; chosen text[]:=p_conditions;
begin
 if me is null then raise exception 'not_allowed'; end if;
 perform 1 from profiles where id=me for update;
 select name into other_name from chronic_conditions where is_other;
 select exists(select 1 from chronic_conditions where name=any(chosen) and is_other) into other_selected;
 normalized:=regexp_replace(trim(coalesce(p_other_name,'')),'\s+',' ','g');
 if other_selected then
  if not valid_maak_other_name(normalized) then raise exception 'invalid_other_name'; end if;
  -- Already listed (by name, or as an alias such as a name an admin linked
  -- before): use that condition instead of asking for a review.
  select c.name into listed from chronic_conditions c
   where c.is_active and not c.is_other and not c.is_placeholder
     and (lower(trim(c.name))=lower(normalized)
          or exists(select 1 from unnest(c.aliases) a where lower(trim(a))=lower(normalized)))
   order by (lower(trim(c.name))=lower(normalized)) desc, c.sort_order, c.name
   limit 1;
  if listed is not null then
   chosen:=array(select distinct x from unnest(array_remove(chosen,other_name)||array[listed]) x);
   other_selected:=false;
  end if;
 end if;
 perform save_maak_profile_multi(p_full_name,p_username,p_role,chosen,p_language,p_description,p_document,p_reapply,p_ai_consent);
 select submitted_name into pending_name from condition_review_requests where user_id=me and status='pending' for update;
 if other_selected then
  if pending_name is distinct from normalized then
   update condition_review_requests set status='withdrawn',reviewed_at=now() where user_id=me and status='pending';
   insert into condition_review_requests(user_id,submitted_name) values(me,normalized);
  end if;
 else
  update condition_review_requests set status='withdrawn',reviewed_at=now() where user_id=me and status='pending';
 end if;
end; $$;

-- 4. Changing a decision -----------------------------------------------------
create or replace function public.review_maak_condition(p_request_id uuid,p_action text,p_condition_id uuid default null,p_name text default null,p_reason text default null)
returns void language plpgsql security definer set search_path=public as $$
declare request condition_review_requests%rowtype; target uuid; canonical text; other_id uuid;
 previous uuid; previous_name text; reused boolean:=false;
begin
 if not is_maak_admin() then raise exception 'not_allowed'; end if;
 if p_action not in ('accept','link','reject') then raise exception 'invalid_review_action'; end if;
 -- Same lock order as profile saves: account first, then request.
 select user_id into target from condition_review_requests where id=p_request_id;
 if target is null then raise exception 'request_changed'; end if;
 perform 1 from profiles where id=target for update;
 select * into request from condition_review_requests where id=p_request_id for update;
 if request.status not in ('pending','accepted','linked','rejected') then raise exception 'request_changed'; end if;
 select id into other_id from chronic_conditions where is_other;

 -- Undo the earlier decision before applying the new one.
 if request.status in ('accepted','linked') and request.condition_id is not null then
  previous:=request.condition_id;
  select name into previous_name from chronic_conditions where id=previous;
  -- Re-accepting a condition this request created keeps it.
  if request.status='accepted' and p_action='accept'
     and lower(regexp_replace(trim(coalesce(p_name,request.submitted_name)),'\s+',' ','g'))=lower(previous_name) then
   reused:=true;
  elsif request.status='linked' and p_action='link' and p_condition_id=previous then
   reused:=true;
  else
   delete from user_conditions where user_id=request.user_id and condition_id=previous;
   if request.status='linked' and not exists(
     select 1 from condition_review_requests r where r.id<>request.id and r.condition_id=previous
       and r.status in ('accepted','linked') and lower(r.submitted_name)=lower(request.submitted_name)) then
    update chronic_conditions set aliases=array(select a from unnest(aliases) a where lower(a)<>lower(request.submitted_name))
     where id=previous;
   end if;
   if request.status='accepted'
      and not exists(select 1 from user_conditions where condition_id=previous)
      and not exists(select 1 from articles where condition_id=previous)
      and not exists(select 1 from condition_review_requests r where r.id<>request.id and r.condition_id=previous) then
    update condition_review_requests set condition_id=null where id=request.id;
    delete from chronic_conditions where id=previous and not is_other and not is_placeholder;
   end if;
  end if;
 end if;

 if p_action='accept' then
  canonical:=regexp_replace(trim(coalesce(p_name,request.submitted_name)),'\s+',' ','g');
  if reused then
   target:=previous; canonical:=previous_name;
  else
   if not valid_maak_other_name(canonical) then raise exception 'invalid_other_name'; end if;
   if exists(select 1 from chronic_conditions where lower(name)=lower(canonical)) then raise exception 'condition_already_listed'; end if;
   insert into chronic_conditions(name,aliases) values(canonical,array[request.submitted_name]) returning id into target;
  end if;
 elsif p_action='link' then
  select id,name into target,canonical from chronic_conditions where id=p_condition_id and is_active and not is_other and not is_placeholder for share;
  if target is null then raise exception 'condition_inactive'; end if;
  update chronic_conditions set aliases=array(select distinct unnest(aliases||array[request.submitted_name])) where id=target;
 else
  if char_length(trim(coalesce(p_reason,''))) not between 1 and 500 then raise exception 'reason_required'; end if;
 end if;
 if p_action in ('accept','link') then
  insert into user_conditions(user_id,condition_id) values(request.user_id,target) on conflict do nothing;
 end if;
 delete from user_conditions where user_id=request.user_id and condition_id=other_id;
 -- Keep legacy projection usable; fallback Other remains only a compatibility label.
 if p_action='reject' or canonical is null then
  select c.name into canonical from user_conditions u join chronic_conditions c on c.id=u.condition_id
   where u.user_id=request.user_id and not c.is_other and not c.is_placeholder
   order by c.is_active desc,c.sort_order,c.name limit 1;
 end if;
 -- Nothing left after undoing an earlier decision: back to the Other label,
 -- as for a first rejection.
 if canonical is null and previous_name is not null then
  select name into canonical from chronic_conditions where id=other_id;
 end if;
 if canonical is not null then
  update help_seeker_profiles set chronic_condition=canonical where user_id=request.user_id
   and chronic_condition in ((select name from chronic_conditions where id=other_id), coalesce(previous_name,''));
  update volunteer_profiles set condition_experience=canonical where user_id=request.user_id
   and condition_experience in ((select name from chronic_conditions where id=other_id), coalesce(previous_name,''));
 end if;
 update condition_review_requests set status=case p_action when 'accept' then 'accepted' when 'link' then 'linked' else 'rejected' end,
 condition_id=case when p_action in ('accept','link') then target end,reason=case when p_action='reject' then trim(p_reason) end,
 reviewed_by=auth.uid(),reviewed_at=now() where id=p_request_id;
end; $$;

-- 5. AI check details ---------------------------------------------------------
alter table public.condition_review_requests add column if not exists ai_summary text;
alter table public.condition_review_requests add column if not exists ai_recommendation text;
alter table public.condition_review_requests add column if not exists ai_similar text[] not null default '{}';
alter table public.condition_review_requests add column if not exists ai_source_name text;
alter table public.condition_review_requests add column if not exists ai_source_url text;

create or replace function public.record_condition_ai_review(
 p_request_id uuid, p_state text, p_summary text default null, p_recommendation text default null,
 p_similar text[] default '{}', p_source_name text default null, p_source_url text default null)
returns void language plpgsql security definer set search_path=public,pg_temp as $$
begin
 if not is_maak_admin() then raise exception 'not_allowed'; end if;
 if p_state is null or p_state not in ('health','warning','unknown') then raise exception 'invalid_ai_state'; end if;
 if p_recommendation is not null and p_recommendation not in ('accept','link','reject','unsure') then
  raise exception 'invalid_ai_state';
 end if;
 if p_source_url is not null and p_source_url !~ '^https://' then raise exception 'invalid_ai_state'; end if;
 update condition_review_requests set ai_state=p_state, ai_checked_at=now(),
  ai_summary=left(nullif(trim(p_summary),''),1200),
  ai_recommendation=p_recommendation,
  ai_similar=coalesce((select array_agg(left(s,80)) from (select unnest(p_similar) s limit 5) q),'{}'),
  ai_source_name=left(nullif(trim(p_source_name),''),120),
  ai_source_url=left(nullif(trim(p_source_url),''),500)
 where id=p_request_id and status<>'withdrawn';
 if not found then raise exception 'request_changed'; end if;
end; $$;

-- The AI check is also available after a decision (to reconsider it).
create or replace function public.record_condition_name_check(p_request_id uuid,p_state text) returns void
language plpgsql security definer set search_path=public as $$
begin
 if not is_maak_admin() then raise exception 'not_allowed'; end if;
 if p_state not in ('health','warning','unknown') or p_state is null then raise exception 'invalid_ai_state'; end if;
 update condition_review_requests set ai_state=p_state,ai_checked_at=now() where id=p_request_id and status<>'withdrawn';
 if not found then raise exception 'request_changed'; end if;
end; $$;

revoke all on function public.admin_condition_usage(uuid), public.admin_delete_maak_condition(uuid),
 public.record_condition_ai_review(uuid,text,text,text,text[],text,text) from public, anon;
grant execute on function public.admin_condition_usage(uuid), public.admin_delete_maak_condition(uuid),
 public.record_condition_ai_review(uuid,text,text,text,text[],text,text),
 public.save_maak_profile_reviewable(text,text,text,text[],text,text,text,boolean,boolean,text),
 public.review_maak_condition(uuid,text,uuid,text,text), public.record_condition_name_check(uuid,text),
 public.my_maak_conditions() to authenticated;

notify pgrst, 'reload schema';
