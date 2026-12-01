// Checks for supabase/migrations/20261130100000_volunteer_health_planner.sql:
// approved volunteers can use My health planner, others still cannot, and
// each member only sees their own reminders.
import {PGlite} from '@electric-sql/pglite';
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';
import {fileURLToPath} from 'node:url';
const base=fileURLToPath(new URL('../../',import.meta.url));
const read=f=>readFileSync(base+f,'utf8');
const planner=read('supabase/migrations/20261130100000_volunteer_health_planner.sql');
const rollback=read('supabase/rollbacks/20261130100000_volunteer_health_planner_rollback.sql');

const db=new PGlite();
await db.exec(read('tests/database/account_blocking/00_supabase_stub.sql').replace(/^\\.*$/gm,''));
await db.exec('alter table storage.objects add column metadata jsonb; grant delete on storage.objects to authenticated;');
await db.exec(read('supabase_schema.sql').replace('create extension if not exists pgcrypto;',''));
for(const f of ['20261018_matching.sql','20261018_condition_reviews.sql','20261021090000_chat_reads_remove_booking.sql']) await db.exec(read('supabase/migrations/'+f));
await db.exec('alter table public.support_requests add column restricted_at timestamptz;');
await db.exec(read('supabase/migrations/20261021_account_blocking.sql'));
await db.exec(read('supabase/migrations/20261128120000_personal_reminders.sql'));

const ids={seeker:'60000000-0000-0000-0000-000000000001',approved:'60000000-0000-0000-0000-000000000002',pending:'60000000-0000-0000-0000-000000000003',admin:'60000000-0000-0000-0000-000000000004'};
for(const [k,id] of Object.entries(ids))await db.query('insert into auth.users(id,email,raw_user_meta_data) values($1,$2,$3)',[id,k+'@example.com',JSON.stringify({full_name:k,username:k,role:k==='seeker'?'help_seeker':'volunteer'})]);
await db.query(`update profiles set role='admin' where id=$1`,[ids.admin]);
await db.query(`update profiles set role='volunteer' where id in ($1,$2)`,[ids.approved,ids.pending]);
for(const [k,s] of [['approved','approved'],['pending','pending_review']])
 await db.query(`insert into volunteer_profiles(user_id,condition_experience,preferred_language,experience_description,status) values($1,'x','English','x',$2) on conflict(user_id) do update set status=excluded.status`,[ids[k],s]);
async function as(name){await db.exec('reset role');await db.query("select set_config('request.jwt.claim.sub',$1,false)",[ids[name]??'']);if(name)await db.exec('set role authenticated');}
const add=who=>as(who).then(()=>db.query(`insert into personal_reminders(user_id,title,type,scheduled_at) values($1,'Pills','medication',now()+interval '1 day')`,[ids[who]]));
async function denied(f){let err;try{await f();}catch(e){err=e;}assert.ok(err,'expected a refusal');}
let n=0;async function check(label,f){await f();n++;console.log('PASS',label);}

await check('PLAN-01 before: approved volunteer cannot add a reminder',()=>denied(()=>add('approved')));
await as(null);
await db.exec(planner);
await db.exec(planner); // repeatable
await check('PLAN-02 help seeker still can',()=>add('seeker'));
await check('PLAN-03 approved volunteer now can, and sees only their own',async()=>{
 await add('approved');
 const {rows}=await db.query('select user_id from personal_reminders');
 assert.deepEqual(rows.map(r=>r.user_id),[ids.approved]);
});
await check('PLAN-04 volunteer under review and admin cannot',async()=>{
 await denied(()=>add('pending'));
 await denied(()=>add('admin'));
});
await check('PLAN-05 cannot add a reminder for someone else',()=>as('approved').then(()=>denied(()=>db.query(`insert into personal_reminders(user_id,title,type,scheduled_at) values($1,'x','other',now())`,[ids.seeker]))));
await check('PLAN-06 blocked volunteer loses access',async()=>{
 await as(null);
 await db.query(`insert into account_blocks(user_id,reason) values($1,'test')`,[ids.approved]);
 await as('approved');
 const {rows}=await db.query('select count(*)::int c from personal_reminders');
 assert.equal(rows[0].c,0);
 await denied(()=>add('approved'));
 await as(null);
 await db.query('delete from account_blocks where user_id=$1',[ids.approved]);
});
await check('PLAN-07 rollback: volunteers lose access again, help seekers keep it',async()=>{
 await as(null);
 await db.exec(rollback);
 await denied(()=>add('approved'));
 await add('seeker');
 await as(null);
 await db.exec(planner);
});
console.log(`All ${n} checks passed.`);
