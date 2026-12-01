-- A condition name an administrator already rejected
--
-- When a member types an "Other" condition that an admin rejected before (for
-- this member or anyone else), the app shows a red notice right away and the
-- profile save refuses it ('condition_previously_rejected'), instead of
-- sending the same name for review again.
--
--  * maak_condition_was_rejected(name): true / false only. It never returns
--    who asked, the reason, or any other request detail. A name that is now a
--    listed condition (or an alias) is never "rejected": it is simply added.
--    If an admin later changes the decision, the name is no longer rejected.
--  * save_maak_profile_reviewable: same as 20261130120000, plus that check.
--
-- Needs 20261130120000_condition_management.sql. Repeatable.

create or replace function public.maak_condition_was_rejected(p_name text)
returns boolean language sql stable security definer set search_path=public,pg_temp as $$
 with n as (select lower(regexp_replace(trim(coalesce(p_name,'')),'\s+',' ','g')) as name)
 select auth.uid() is not null
   and (select name from n) <> ''
   and exists(select 1 from condition_review_requests r, n
              where r.status='rejected'
                and lower(regexp_replace(trim(r.submitted_name),'\s+',' ','g'))=n.name)
   and not exists(select 1 from chronic_conditions c, n
              where c.is_active and not c.is_other and not c.is_placeholder
                and (lower(trim(c.name))=n.name
                     or exists(select 1 from unnest(c.aliases) a where lower(trim(a))=n.name)));
$$;
revoke all on function public.maak_condition_was_rejected(text) from public, anon;
grant execute on function public.maak_condition_was_rejected(text) to authenticated;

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
  -- An admin already rejected this name: do not send it for review again.
  if other_selected and maak_condition_was_rejected(normalized) then
   raise exception 'condition_previously_rejected';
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
revoke all on function public.save_maak_profile_reviewable(text,text,text,text[],text,text,text,boolean,boolean,text) from public, anon;
grant execute on function public.save_maak_profile_reviewable(text,text,text,text[],text,text,text,boolean,boolean,text) to authenticated;
