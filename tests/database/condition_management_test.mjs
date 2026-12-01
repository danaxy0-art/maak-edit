// Checks for supabase/migrations/20261130120000_condition_management.sql:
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
await db.exec(conditions); // repeatable
for(const [k,id] of Object.entries(ids))await db.query('insert into auth.users(id,email,raw_user_meta_data) values($1,$2,$3)',[id,k+'@example.com',JSON.stringify({full_name:k,username:k,role:k==='vera'?'volunteer':'help_seeker'})]);
await db.query(`update profiles set role='admin' where id=$1`,[ids.admin]);
await db.query("insert into storage.objects(bucket_id,name) values('verification-documents',$1)",[`${ids.vera}/proof.pdf`]);
async function as(name){await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[ids[name]??'']);if(name)await db.exec('set role authenticated');}
const save=`select save_maak_profile_reviewable($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)`;
const seekerSave=(who,conds,other)=>as(who).then(()=>db.query(save,[who,who,'help_seeker',conds,'English','Support',null,false,false,other]));
const mine=async who=>{await as(who);return (await db.query('select * from my_maak_conditions()')).rows.map(r=>r.my_maak_conditions.name).sort();};
const cid=async name=>{await as('');return (await db.query('select id from chronic_conditions where name=$1',[name])).rows[0]?.id;};
const pendingFor=async who=>{await as('');return (await db.query("select id from condition_review_requests where user_id=$1 and status='pending'",[ids[who]])).rows[0]?.id;};

await check('COND-01 placeholder exists, hidden and protected',async()=>{
 await as('');
 const p=(await db.query('select name,is_active,is_placeholder from chronic_conditions where is_placeholder')).rows;
 assert.equal(p.length,1);assert.equal(p[0].name,'Not specified');assert.equal(p[0].is_active,false);
 await fails("update chronic_conditions set is_active=true where is_placeholder",[],'reserved_condition');
 await fails("update chronic_conditions set name='X' where is_placeholder",[],'reserved_condition');
});

await check('COND-02 typing a listed name (or alias) adds that condition, no request',async()=>{
 await seekerSave('dana',['Other'],'سكري');
 assert.deepEqual(await mine('dana'),['Diabetes']);
 assert.equal(await pendingFor('dana'),undefined);
 await seekerSave('dana',['Asthma','Other'],'  diabetes ');
 assert.deepEqual(await mine('dana'),['Asthma','Diabetes']);
});

let lupusReq;
await check('COND-03 a previously linked name is added automatically for the next member',async()=>{
 await seekerSave('omar',['Other'],'Sugar disease');
 lupusReq=await pendingFor('omar');
 const diabetes=await cid('Diabetes');
 await as('admin');
 await db.query("select review_maak_condition($1,'link',$2,null,null)",[lupusReq,diabetes]);
 assert.deepEqual(await mine('omar'),['Diabetes']);
 // Someone else types the same name later: no duplicate message, no request.
 await seekerSave('dana',['Other'],'sugar disease');
 assert.deepEqual(await mine('dana'),['Diabetes']);
 assert.equal(await pendingFor('dana'),undefined);
});

await check('COND-04 changing a decision: linked -> accepted as a new condition',async()=>{
 await as('admin');
 await db.query("select review_maak_condition($1,'accept',null,'Sugar disease',null)",[lupusReq]);
 assert.deepEqual(await mine('omar'),['Sugar disease']);
 await as('');
 const aliases=(await db.query("select aliases from chronic_conditions where name='Diabetes'")).rows[0].aliases;
 // Dana still uses that alias through her own (auto) choice? No request of hers: alias removed only if no other link.
 assert.equal(aliases.map(a=>a.toLowerCase()).includes('sugar disease'),false);
 const st=(await db.query('select status,condition_id from condition_review_requests where id=$1',[lupusReq])).rows[0];
 assert.equal(st.status,'accepted');
});

await check('COND-05 changing again: accepted -> rejected removes the unused new condition',async()=>{
 await as('admin');
 await db.query("select review_maak_condition($1,'reject',null,null,'Same as diabetes')",[lupusReq]);
 assert.equal(await cid('Sugar disease'),undefined);
 assert.deepEqual(await mine('omar'),[]);
 await as('');
 assert.equal((await db.query('select chronic_condition from help_seeker_profiles where user_id=$1',[ids.omar])).rows[0].chronic_condition==='Sugar disease',false);
});

await check('COND-06 and back: rejected -> linked',async()=>{
 const asthma=await cid('Asthma');
 await as('admin');
 await db.query("select review_maak_condition($1,'link',$2,null,null)",[lupusReq,asthma]);
 assert.deepEqual(await mine('omar'),['Asthma']);
 await as('');
 assert.equal((await db.query('select status from condition_review_requests where id=$1',[lupusReq])).rows[0].status,'linked');
});

await check('COND-07 only admins can change decisions, delete or record AI reviews',async()=>{
 const asthma=await cid('Asthma');
 await as('dana');
 await fails("select review_maak_condition($1,'reject',null,null,'x')",[lupusReq],'not_allowed');
 await fails('select admin_delete_maak_condition($1)',[asthma],'not_allowed');
 await as('dana');
 await fails("select record_condition_ai_review($1,'health','s','accept','{}',null,null)",[lupusReq],'not_allowed');
});

await check('COND-08 AI review details are stored (also after a decision)',async()=>{
 await as('admin');
 await db.query("select record_condition_ai_review($1,'health','A chronic inflammatory disease.','link',$2,'MedlinePlus','https://medlineplus.gov/lupus.html')",[lupusReq,['Asthma','Diabetes']]);
 await as('');
 const r=(await db.query('select ai_state,ai_summary,ai_recommendation,ai_similar,ai_source_name,ai_source_url from condition_review_requests where id=$1',[lupusReq])).rows[0];
 assert.equal(r.ai_state,'health');assert.equal(r.ai_recommendation,'link');assert.deepEqual(r.ai_similar,['Asthma','Diabetes']);
 assert.equal(r.ai_source_url,'https://medlineplus.gov/lupus.html');
 await as('admin');
 await fails("select record_condition_ai_review($1,'health','x','accept','{}','X','http://insecure.example')",[lupusReq],'invalid_ai_state');
});

let migraine;
await check('COND-09 usage counts for the delete confirmation',async()=>{
 await as('');
 await db.query("insert into chronic_conditions(name) values('Migraine')");
 migraine=await cid('Migraine');
 await seekerSave('dana',['Migraine'],null);            // only condition
 await seekerSave('omar',['Migraine','Asthma'],null);   // has another
 await as('');
 await db.query("insert into articles(title,status,condition_id,published_at) values('About migraine','published',$1,now())",[migraine]);
 await as('admin');
 const u=(await db.query('select admin_condition_usage($1) u',[migraine])).rows[0].u;
 assert.equal(u.members,2);assert.equal(u.only_condition,1);assert.equal(u.articles,1);
});

await check('COND-10 deleting notifies every member, prompts those left with none, keeps articles',async()=>{
 await as('admin');
 const r=(await db.query('select admin_delete_maak_condition($1) r',[migraine])).rows[0].r;
 assert.equal(r.notified,2);assert.equal(r.prompted,1);
 await as('');
 assert.equal(await cid('Migraine'),undefined);
 const notes=(await db.query("select user_id,title from notifications where kind='condition_removed' order by title")).rows;
 assert.equal(notes.length,2);
 assert.ok(notes.some(x=>x.user_id===ids.dana&&x.title==='Please update your conditions'));
 assert.ok(notes.some(x=>x.user_id===ids.omar&&x.title==='A condition was removed from your profile'));
 const dana=(await db.query('select conditions_update_required,removed_condition_name from profiles where id=$1',[ids.dana])).rows[0];
 assert.equal(dana.conditions_update_required,true);assert.equal(dana.removed_condition_name,'Migraine');
 const omar=(await db.query('select conditions_update_required from profiles where id=$1',[ids.omar])).rows[0];
 assert.equal(omar.conditions_update_required,false);
 // Dana keeps a valid profile with the placeholder; it is never shown as hers.
 assert.equal((await db.query('select chronic_condition from help_seeker_profiles where user_id=$1',[ids.dana])).rows[0].chronic_condition,'Not specified');
 assert.deepEqual(await mine('dana'),[]);
 assert.deepEqual(await mine('omar'),['Asthma']);
 await as('');
 assert.equal((await db.query("select condition_id from articles where title='About migraine'")).rows[0].condition_id,null);
});

await check('COND-11 choosing conditions again clears the prompt and the placeholder',async()=>{
 await seekerSave('dana',['Asthma'],null);
 assert.deepEqual(await mine('dana'),['Asthma']);
 await as('');
 const dana=(await db.query('select conditions_update_required,removed_condition_name from profiles where id=$1',[ids.dana])).rows[0];
 assert.equal(dana.conditions_update_required,false);assert.equal(dana.removed_condition_name,null);
 const ph=(await db.query('select count(*)::int n from user_conditions u join chronic_conditions c on c.id=u.condition_id where c.is_placeholder')).rows[0].n;
 assert.equal(ph,0);
});

await check('COND-12 Other and the placeholder cannot be deleted',async()=>{
 await as('admin');
 await fails("select admin_delete_maak_condition((select id from chronic_conditions where is_other))",[],'reserved_condition');
 await fails("select admin_delete_maak_condition((select id from chronic_conditions where is_placeholder))",[],'reserved_condition');
});

await check('COND-13 rollback restores the previous functions',async()=>{
 await as('');
 await db.exec(rollback);
 const has=(await db.query("select count(*)::int n from pg_proc where proname in ('admin_delete_maak_condition','admin_condition_usage','record_condition_ai_review')")).rows[0].n;
 assert.equal(has,0);
 await db.exec(conditions);
});

console.log(`\nAll ${n} checks passed.`);
