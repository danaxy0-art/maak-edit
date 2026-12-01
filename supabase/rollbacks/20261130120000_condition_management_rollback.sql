-- Rollback for 20261130120000_condition_management.sql
-- Restores the earlier condition functions (20261018_condition_reviews.sql and
-- 20261021_account_blocking.sql) and removes the new ones.
-- Kept on purpose: the placeholder condition and the new columns (members who
-- lost their only condition still point at the placeholder; the columns hold
-- AI review history). Deleted conditions are not restored.

drop trigger if exists maak_clear_conditions_prompt on public.user_conditions;
drop function if exists public.clear_maak_conditions_prompt();
drop function if exists public.admin_delete_maak_condition(uuid);
drop function if exists public.admin_condition_usage(uuid);
drop function if exists public.record_condition_ai_review(uuid,text,text,text,text[],text,text);

create or replace function public.guard_other_condition_name() returns trigger language plpgsql set search_path=public as $$
begin
 if old.is_other and (new.name is distinct from old.name or new.is_other is distinct from old.is_other) then raise exception 'reserved_condition'; end if;
 return new;
end; $$;

create or replace function public.save_maak_profile_reviewable(
 p_full_name text,p_username text,p_role text,p_conditions text[],p_language text,
 p_description text default '',p_document text default null,p_reapply boolean default false,
 p_ai_consent boolean default false,p_other_name text default null)
returns void language plpgsql security definer set search_path=public as $$
declare me uuid:=auth.uid(); other_selected boolean; normalized text; pending_name text;
begin
 if me is null then raise exception 'not_allowed'; end if;
 perform 1 from profiles where id=me for update;
 select exists(select 1 from chronic_conditions where name=any(p_conditions) and is_other) into other_selected;
 normalized:=regexp_replace(trim(coalesce(p_other_name,'')),'\s+',' ','g');
 if other_selected then
  if not valid_maak_other_name(normalized) then raise exception 'invalid_other_name'; end if;
  if exists(select 1 from chronic_conditions c where c.is_active and not c.is_other
   and (lower(trim(c.name))=lower(normalized) or exists(select 1 from unnest(c.aliases) a where lower(trim(a))=lower(normalized))))
  then raise exception 'condition_already_listed'; end if;
 end if;
 perform save_maak_profile_multi(p_full_name,p_username,p_role,p_conditions,p_language,p_description,p_document,p_reapply,p_ai_consent);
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

create or replace function public.review_maak_condition(p_request_id uuid,p_action text,p_condition_id uuid default null,p_name text default null,p_reason text default null)
returns void language plpgsql security definer set search_path=public as $$
declare request condition_review_requests%rowtype; target uuid; canonical text; selected_role text; other_id uuid;
begin
 if not is_maak_admin() then raise exception 'not_allowed'; end if;
 -- Same lock order as profile saves: account first, then request.
 select user_id into target from condition_review_requests where id=p_request_id;
 if target is null then raise exception 'request_changed'; end if;
 perform 1 from profiles where id=target for update;
 select * into request from condition_review_requests where id=p_request_id for update;
 if request.status<>'pending' then raise exception 'request_changed'; end if;
 if p_action='accept' then
  canonical:=regexp_replace(trim(coalesce(p_name,request.submitted_name)),'\s+',' ','g');
  if not valid_maak_other_name(canonical) then raise exception 'invalid_other_name'; end if;
  if exists(select 1 from chronic_conditions where lower(name)=lower(canonical)) then raise exception 'condition_already_listed'; end if;
  insert into chronic_conditions(name,aliases) values(canonical,array[request.submitted_name]) returning id into target;
 elsif p_action='link' then
  select id,name into target,canonical from chronic_conditions where id=p_condition_id and is_active and not is_other for share;
  if target is null then raise exception 'condition_inactive'; end if;
  update chronic_conditions set aliases=array(select distinct unnest(aliases||array[request.submitted_name])) where id=target;
 elsif p_action='reject' then
  if char_length(trim(coalesce(p_reason,''))) not between 1 and 500 then raise exception 'reason_required'; end if;
 else raise exception 'invalid_review_action'; end if;
 if p_action in ('accept','link') then
  insert into user_conditions(user_id,condition_id) values(request.user_id,target) on conflict do nothing;
 end if;
 select id into other_id from chronic_conditions where is_other;
 delete from user_conditions where user_id=request.user_id and condition_id=other_id;
 -- Keep legacy projection usable; fallback Other remains only a compatibility label.
 if p_action='reject' then
  select c.name into canonical from user_conditions u join chronic_conditions c on c.id=u.condition_id where u.user_id=request.user_id and not c.is_other order by c.is_active desc,c.sort_order,c.name limit 1;
 end if;
 if canonical is not null then
  update help_seeker_profiles set chronic_condition=canonical where user_id=request.user_id and chronic_condition=(select name from chronic_conditions where id=other_id);
  update volunteer_profiles set condition_experience=canonical where user_id=request.user_id and condition_experience=(select name from chronic_conditions where id=other_id);
 end if;
 update condition_review_requests set status=case p_action when 'accept' then 'accepted' when 'link' then 'linked' else 'rejected' end,
 condition_id=case when p_action in ('accept','link') then target end,reason=case when p_action='reject' then trim(p_reason) end,
 reviewed_by=auth.uid(),reviewed_at=now() where id=p_request_id;
end; $$;

create or replace function public.record_condition_name_check(p_request_id uuid,p_state text) returns void
language plpgsql security definer set search_path=public as $$
begin
 if not is_maak_admin() then raise exception 'not_allowed'; end if;
 if p_state not in ('health','warning','unknown') or p_state is null then raise exception 'invalid_ai_state'; end if;
 update condition_review_requests set ai_state=p_state,ai_checked_at=now() where id=p_request_id and status='pending';
 if not found then raise exception 'request_changed'; end if;
end; $$;

create or replace function public.my_maak_conditions() returns setof jsonb
language sql stable security definer set search_path=public,pg_temp as $$
 select jsonb_build_object('id',c.id,'name',c.name,'is_active',c.is_active)
 from user_conditions u join chronic_conditions c on c.id=u.condition_id
 where u.user_id=auth.uid() and is_maak_active() order by c.sort_order,c.name;
$$;

notify pgrst, 'reload schema';
