// Checks for supabase/migrations/20261130110000_article_publish_dates.sql:
// every published article has a publish date, and the admin list is ordered
// by it. Run: cd tests/database && npm install && node article_publish_dates_test.mjs
import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
const base=fileURLToPath(new URL('../../',import.meta.url));
const read=f=>readFileSync(base+f,'utf8');
const migration=read('supabase/migrations/20261126000000_article_management_comments.sql');
const dates=read('supabase/migrations/20261130110000_article_publish_dates.sql');
const rollback=read('supabase/rollbacks/20261130110000_article_publish_dates_rollback.sql');

async function setup({production}){
 const db=new PGlite();
 await db.exec(read('tests/database/account_blocking/00_supabase_stub.sql').replace(/^\\.*$/gm,''));
 await db.exec('alter table storage.objects add column metadata jsonb; grant delete on storage.objects to authenticated;');
 await db.exec(read('supabase_schema.sql').replace('create extension if not exists pgcrypto;',''));
 for(const f of ['20261018_matching.sql','20261018_condition_reviews.sql','20261021090000_chat_reads_remove_booking.sql']) await db.exec(read('supabase/migrations/'+f));
 await db.exec('alter table public.support_requests add column restricted_at timestamptz;');
 await db.exec(read('supabase/migrations/20261021_account_blocking.sql'));
 await db.exec(`create schema vault; create schema net;
  create table vault.decrypted_secrets(name text primary key, decrypted_secret text);
  insert into vault.decrypted_secrets values('maak_project_url','https://ref.supabase.co'),('maak_push_secret','s');
  create table net.calls(id serial, body jsonb);
  create function net.http_post(url text, body jsonb, params jsonb default '{}', headers jsonb default '{}', timeout_milliseconds int default 5000)
   returns bigint language sql as $$ insert into net.calls(body) values(body) returning id::bigint $$;`);
 await db.exec(read('supabase/migrations/20261106000000_push_notifications.sql').replace('create extension if not exists pg_net with schema extensions;',''));
 if(production){
  // Approximates the live Health Library: tables made outside the repo, with
  // their own policies, a like-count RPC and foreign keys WITHOUT cascade.
  await db.exec(`
   create table public.illness_types(id uuid primary key default gen_random_uuid(), name text not null);
   -- Stricter than the app needs, like some live copies: NOT NULL on optional
   -- fields (error 23502 on save before the fix) and an extra required column.
   create table public.articles(id uuid primary key default gen_random_uuid(), title text not null, summary text,
    content text, illness_type_id uuid not null references illness_types(id), source_name text not null, source_url text, image_url text,
    status text default 'draft', published_at timestamptz not null default now(), created_at timestamptz default now(), updated_at timestamptz default now(),
    author text not null);
   create table public.article_likes(user_id uuid references auth.users(id), article_id uuid references articles(id), primary key(user_id,article_id));
   create table public.saved_articles(user_id uuid references auth.users(id), article_id uuid references articles(id), primary key(user_id,article_id));
   alter table articles enable row level security; create policy prod_read on articles for select to authenticated using(status='published');
   alter table illness_types enable row level security; create policy prod_types on illness_types for select to authenticated using(true);
   alter table article_likes enable row level security; create policy prod_likes on article_likes for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
   alter table saved_articles enable row level security; create policy prod_saves on saved_articles for all to authenticated using(user_id=auth.uid()) with check(user_id=auth.uid());
   grant select on articles, illness_types to authenticated; grant select,insert,delete on article_likes, saved_articles to authenticated;
   create function public.health_article_like_counts() returns table(article_id uuid, like_count integer) language sql security definer as
    $$ select article_id, count(*)::int from article_likes group by article_id $$;
   grant execute on function public.health_article_like_counts() to authenticated;
   insert into illness_types(name) values('diabetes'),('Migraine');
   insert into articles(title,summary,content,illness_type_id,status,source_name,author) select 'Legacy diabetes','s','c',id,'published','WHO','x' from illness_types where name='diabetes';
   insert into articles(title,summary,content,illness_type_id,status,source_name,author) select 'Legacy migraine','s','c',id,'published','WHO','x' from illness_types where name='Migraine';`);
 }
 await db.exec(migration);
 await db.exec(migration); // repeatable
 return db;
}


let n=0;async function check(label,f){await f();n++;console.log('PASS',label);}
const admin='40000000-0000-0000-0000-000000000001';
const db=await setup({production:false});
await db.query('insert into auth.users(id,raw_user_meta_data) values($1,$2)',[admin,JSON.stringify({full_name:'Admin',role:'help_seeker'})]);
await db.query(`update profiles set role='admin' where id=$1`,[admin]);
// Inserted straight into the table, like the example articles: published,
// but no publish date. One older, one newer; one draft.
await db.exec(`
 insert into articles(id,title,status,created_at,updated_at) values
  ('a0000000-0000-0000-0000-00000000000a','Older published','published','2026-10-01','2026-10-02'),
  ('b0000000-0000-0000-0000-00000000000b','Newer published','published','2026-11-01','2026-11-03'),
  ('c0000000-0000-0000-0000-00000000000c','A draft','draft','2026-11-20','2026-11-25');`);
await db.exec(dates);
await db.exec(dates); // repeatable

await check('DATE-01 backfill: published articles without a date get their last update time',async()=>{
 const r=(await db.query(`select title,published_at,updated_at from articles order by title`)).rows;
 const by=Object.fromEntries(r.map(x=>[x.title,x]));
 for(const t of ['Older published','Newer published'])
  assert.equal(new Date(by[t].published_at).toISOString(),new Date(by[t].updated_at).toISOString(),t);
 assert.equal(by['A draft'].published_at,null);
});

await check('DATE-02 a direct insert as published gets a publish date',async()=>{
 await db.exec(`insert into articles(id,title,status) values('d0000000-0000-0000-0000-00000000000d','Inserted live','published')`);
 const r=(await db.query(`select published_at from articles where title='Inserted live'`)).rows[0];
 assert.ok(r.published_at);
});

await check('DATE-03 publishing a draft directly sets the date; drafts back and forth keep it',async()=>{
 await db.exec(`update articles set status='published' where title='A draft'`);
 const first=(await db.query(`select published_at from articles where title='A draft'`)).rows[0].published_at;
 assert.ok(first);
 await db.exec(`update articles set status='draft' where title='A draft'`);
 await db.exec(`update articles set status='published' where title='A draft'`);
 const again=(await db.query(`select published_at from articles where title='A draft'`)).rows[0].published_at;
 assert.equal(new Date(again).toISOString(),new Date(first).toISOString());
 await db.exec(`update articles set status='draft' where title='A draft'`);
});

await check('DATE-04 admin list: published by publish date (newest first), then drafts',async()=>{
 await db.exec(`update articles set published_at='2026-11-28' where title='Inserted live'`);
 await db.exec(`reset role`);
 await db.query("select set_config('request.jwt.claim.sub',$1,false)",[admin]);
 await db.exec('set role authenticated');
 const titles=(await db.query('select title from admin_list_articles()')).rows.map(r=>r.title);
 await db.exec('reset role');
 assert.deepEqual(titles,['Inserted live','Newer published','Older published','A draft']);
});

await check('DATE-05 rollback removes the trigger; publish dates stay',async()=>{
 await db.exec(rollback);
 await db.exec(`insert into articles(title,status) values('After rollback','published')`);
 const r=(await db.query(`select published_at from articles where title='After rollback'`)).rows[0];
 assert.equal(r.published_at,null);
 const kept=(await db.query(`select count(*)::int n from articles where status='published' and published_at is not null`)).rows[0].n;
 assert.equal(kept,3);
});

console.log(`\nAll ${n} checks passed.`);
