// Checks for supabase/migrations/20261201090000_rejected_condition_names.sql
// (setup copied from condition_management_test.mjs).
// Was: checks for 20261130120000_condition_management.sql:
// deleting conditions (notifications, placeholder, prompt), listed names
// added directly, changing review decisions, and AI review details.
// Run: cd tests/database && npm install && node condition_management_test.mjs
import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
const base=fileURLToPath(new URL('../../',import.meta.url));
const read=f=>readFileSync(base+f,'utf8');
const migration=read('supabase/migrations/20261126000000_article_management_comments.sql');
const conditions=read('supabase/migrations/20261130120000_condition_management.sql');
const rejected=read('supabase/migrations/20261201090000_rejected_condition_names.sql');
const rejectedRollback=read('supabase/rollbacks/20261201090000_rejected_condition_names_rollback.sql');
const rollback=read('supabase/rollbacks/20261130120000_condition_management_rollback.sql');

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


const ids={admin:'50000000-0000-0000-0000-000000000001',dana:'50000000-0000-0000-0000-000000000002',omar:'50000000-0000-0000-0000-000000000003',vera:'50000000-0000-0000-0000-000000000004'};
let n=0;async function check(label,f){await f();n++;console.log('PASS',label);}
async function fails(sql,args=[],code){let err;try{await db.query(sql,args);}catch(e){err=e;}assert.ok(err,'expected failure: '+sql);if(code)assert.match(String(err.message),new RegExp(code));}
const db=await setup({production:false});
await db.exec(conditions);
await db.exec(conditions);
await db.exec(rejected);
await db.exec(rejected); // repeatable
for(const [k,id] of Object.entries(ids))await db.query('insert into auth.users(id,email,raw_user_meta_data) values($1,$2,$3)',[id,k+'@example.com',JSON.stringify({full_name:k,username:k,role:k==='vera'?'volunteer':'help_seeker'})]);
await db.query(`update profiles set role='admin' where id=$1`,[ids.admin]);
await db.query("insert into storage.objects(bucket_id,name) values('verification-documents',$1)",[`${ids.vera}/proof.pdf`]);
async function as(name){await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[ids[name]??'']);if(name)await db.exec('set role authenticated');}
const save=`select save_maak_profile_reviewable($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`;
const seekerSave=(who,conds,other)=>as(who).then(()=>db.query(save,[who,who,'help_seeker',conds,'English','Support',null,false,false,other]));
const mine=async who=>{await as(who);return (await db.query('select * from my_maak_conditions()')).rows.map(r=>r.my_maak_conditions.name).sort();};
const cid=async name=>{await as('');return (await db.query('select id from chronic_conditions where name=$1',[name])).rows[0]?.id;};
const pendingFor=async who=>{await as('');return (await db.query("select id from condition_review_requests where user_id=$1 and status='pending'",[ids[who]])).rows[0]?.id;};


const wasRejected=async(who,name)=>{await as(who);return (await db.query('select maak_condition_was_rejected($1) r',[name])).rows[0].r;};

await check('REJ-01 a rejected name is rejected for everyone (any case/spacing); others are not',async()=>{
 await seekerSave('dana',['Other'],'Moon sickness');
 const req=await pendingFor('dana');
 await as('admin');
 await db.query("select review_maak_condition($1,'reject',null,null,'Not a medical condition')",[req]);
 assert.equal(await wasRejected('dana','Moon sickness'),true);
 assert.equal(await wasRejected('omar','  moon   SICKNESS '),true);
 assert.equal(await wasRejected('omar','Moon'),false);
 assert.equal(await wasRejected('omar',''),false);
});
await check('REJ-02 saving a rejected name is refused; nothing is changed',async()=>{
 await as('');
 const before=(await db.query("select count(*)::int c from condition_review_requests")).rows[0].c;
 await as('omar');
 await fails(save,['omar','omar','help_seeker',['Other'],'English','Support',null,false,false,'moon sickness'],'condition_previously_rejected');
 await as('');
 assert.equal((await db.query("select count(*)::int c from condition_review_requests")).rows[0].c,before);
});
await check('REJ-03 a listed name wins over an old rejection',async()=>{
 await as('');
 await db.query("update chronic_conditions set aliases=aliases||array['Moon sickness'] where name='Asthma'");
 assert.equal(await wasRejected('omar','Moon sickness'),false);
 await seekerSave('omar',['Other'],'Moon sickness');
 assert.deepEqual(await mine('omar'),['Asthma']);
 await as('');
 await db.query("update chronic_conditions set aliases=array_remove(aliases,'Moon sickness') where name='Asthma'");
});
await check('REJ-04 changing the decision clears the rejection',async()=>{
 await as('');
 const req=(await db.query("select id from condition_review_requests where status='rejected' limit 1")).rows[0].id;
 await as('admin');
 await db.query("select review_maak_condition($1,'accept',null,'Moon sickness',null)",[req]);
 assert.equal(await wasRejected('omar','Moon sickness'),false);
});
await check('REJ-05 signed-out callers cannot use the check',async()=>{
 await as(''); await db.exec('set role anon');
 await fails("select maak_condition_was_rejected('x')",[],'permission denied');
 await db.exec('reset role');
});
await check('REJ-06 rollback: saves go back to sending the name for review',async()=>{
 await seekerSave('dana',['Other'],'Cloud fever');
 const req=await pendingFor('dana');
 await as('admin');
 await db.query("select review_maak_condition($1,'reject',null,null,'No')",[req]);
 await as(''); await db.exec(rejectedRollback);
 await seekerSave('omar',['Other'],'Cloud fever');
 assert.ok(await pendingFor('omar'));
 await as(''); await db.exec(rejected);
});
console.log(`All ${n} checks passed.`);
