-- Rollback for 20261130110000_article_publish_dates.sql
-- Removes the trigger and restores the admin list order (last edit first).
-- Publish dates filled in by the backfill are kept: they are correct data.

drop trigger if exists maak_article_published_at on public.articles;
drop function if exists public.set_maak_article_published_at();

create or replace function public.admin_list_articles()
returns table(id uuid, title text, summary text, content text, condition_id uuid,
  condition_name text, source_name text, source_url text, image_url text, status text,
  published_at timestamptz, created_at timestamptz, updated_at timestamptz,
  like_count bigint, comment_count bigint)
language plpgsql stable security definer set search_path=public,pg_temp as $$
begin
 if not is_maak_admin() then raise exception 'not_allowed'; end if;
 return query
  select a.id, a.title, a.summary, a.content, a.condition_id, c.name,
   a.source_name, a.source_url, a.image_url, a.status, a.published_at,
   a.created_at, a.updated_at,
   (select count(*) from article_likes l where l.article_id=a.id),
   (select count(*) from article_comments m where m.article_id=a.id)
  from articles a left join chronic_conditions c on c.id=a.condition_id
  order by coalesce(a.updated_at, a.created_at) desc;
end; $$;

notify pgrst, 'reload schema';
