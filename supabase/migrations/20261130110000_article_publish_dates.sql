-- Articles are ordered by their publish date
--
-- The Health Library sorts by published_at and only falls back to created_at
-- when an article has none. admin_save_article and admin_set_article_status
-- set published_at, but an article made published another way (inserted or
-- edited directly in the table, as with the example articles) had no
-- publish date, so it was ordered by when it was created.
--
--  1. Backfill: published articles with no publish date get the time they
--     were last updated (the best record of when they went live), or created.
--  2. Trigger: whenever an article is saved as published without a publish
--     date, it gets one (now). An existing publish date is never changed, so
--     moving an article to drafts and back keeps its original date, as in
--     admin_save_article.
--  3. admin_list_articles orders by publish date too: published articles by
--     publish date (newest first), then drafts by last edit.
--
-- Repeatable.

update public.articles
   set published_at = coalesce(updated_at, created_at, now())
 where status = 'published' and published_at is null;

create or replace function public.set_maak_article_published_at()
returns trigger language plpgsql set search_path = public, pg_temp as $$
begin
  if new.status = 'published' and new.published_at is null then
    new.published_at := now();
  end if;
  return new;
end; $$;

drop trigger if exists maak_article_published_at on public.articles;
create trigger maak_article_published_at
  before insert or update of status, published_at on public.articles
  for each row execute function public.set_maak_article_published_at();

-- Same columns and checks as before (20261126000000); only the order changes.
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
  order by (a.status = 'published') desc,
           a.published_at desc nulls last,
           coalesce(a.updated_at, a.created_at) desc;
end; $$;

notify pgrst, 'reload schema';
