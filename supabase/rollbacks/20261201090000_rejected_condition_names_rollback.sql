-- Rollback for 20261201090000_rejected_condition_names.sql: the profile save
-- goes back to the 20261130120000 version and the check is removed.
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
revoke all on function public.save_maak_profile_reviewable(text,text,text,text[],text,text,text,boolean,boolean,text) from public, anon;
grant execute on function public.save_maak_profile_reviewable(text,text,text,text[],text,text,text,boolean,boolean,text) to authenticated;
drop function if exists public.maak_condition_was_rejected(text);
