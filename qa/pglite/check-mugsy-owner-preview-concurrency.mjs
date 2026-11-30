import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import pg from 'pg'
import { createActivityInboxFixture, inboxMigration } from './activity-inbox-fixture.mjs'
const host=process.env.MUGSY_OWNER_PREVIEW_TEST_SOCKET
if(!host?.startsWith('/tmp/mugsy-groups-pg-socket-')) throw new Error('Explicit disposable owner-preview Unix socket required')
const config={host,port:55484,database:'mugsy_owner_preview_contracts',application_name:'mugsy-disposable-owner-preview'}
const a=new pg.Client(config),b=new pg.Client(config),c=new pg.Client(config)
const id=n=>`10000000-0000-4000-8000-${String(n).padStart(12,'0')}`,nonce='a'.repeat(64)
let checks=0
const eq=(x,y,m)=>{assert.deepEqual(x,y,m);checks++}
const value=async(client,sql,args=[])=>(await client.query(sql,args)).rows[0]?.result
const actor=(client,u='')=>client.query("select set_config('test.actor',$1,false),set_config('test.role',$2,false),set_config('request.headers','',false)",[u,u?'authenticated':'service_role'])
const claim=(client,g)=>value(client,'select public.claim_mugsy_owner_preview_v1($1,$2) as result',[g,nonce])
const check=(client,g,row)=>value(client,'select public.revalidate_mugsy_owner_preview_v1($1,$2,$3) as result',[g,row.claim_token,row.lease_version])
const waiting=async fn=>{let done=false;const result=fn().then(result=>({result})).catch(error=>({error})).finally(()=>{done=true});await new Promise(resolve=>setTimeout(resolve,80));eq(done,false,'second worker waits for committed account/grant state');return{result}}
const seed=async n=>{
 const u=id(n),d=id(n+100),g=id(n+200),o=id(n+300)
 await a.query('insert into public.users(id,username) values($1,\'internal\')',[u]);await actor(a,u);await value(a,'select public.get_mugsy_preferences_v1() as result')
 await a.query("update private.mugsy_preferences set timezone_name='UTC',window_start_minute=0,window_end_minute=1440 where user_id=$1",[u])
 await a.query("insert into public.user_devices(id,user_id,device_id,push_token,environment,last_seen_at,mugsy_capability_version,mugsy_baseline_ready) values($1,$2,$1,repeat('a',64),'sandbox',now(),1,true)",[d,u])
 await a.query(`insert into private.mugsy_owner_previews(id,user_id,device_record_id,installation_id,environment,occurrence_id,template_id,nonce_sha256,preference_revision,internal_only,requested_consent_at,os_permission_confirmed_at,expires_at)
 values($1,$2,$3,$3,'sandbox',$4,'second_memory_1',encode(sha256(convert_to($5,'UTF8')),'hex'),0,true,now(),now(),now()+interval '10 minutes')`,[g,u,d,o,nonce])
 await actor(a);return{u,d,g,o}
}
try{
 await Promise.all([a.connect(),b.connect(),c.connect()])
 eq(await value(a,'select current_database() as result'),config.database)
 eq((await a.query('show listen_addresses')).rows[0].listen_addresses,'')
 await a.query('drop schema if exists private cascade;drop schema if exists auth cascade;drop schema public cascade;create schema public;')
 const adapter={query:(...args)=>a.query(...args),exec:sql=>a.query(sql.replaceAll(/create role (anon|authenticated|service_role);/g,(_,r)=>`do $$begin if not exists(select 1 from pg_roles where rolname='${r}') then create role ${r};end if;end$$;`))}
 await createActivityInboxFixture(adapter)
 for(const file of [inboxMigration,'20261130182037_mugsy_rich_owner_preview_v1.sql']) await a.query(await fs.readFile(new URL('../../supabase/migrations/'+file,import.meta.url),'utf8'))
 await a.query("update private.mugsy_delivery_control set mode='shadow',shadow_started_at=now()-interval '5 days'")
 const controlBefore=await value(a,'select to_jsonb(c) as result from private.mugsy_delivery_control c')
 for(const client of [a,b,c])await actor(client)
 const first=await seed(1501)
 await a.query('begin');const won=await claim(a,first.g);eq(won.eligible,true)
 const duplicate=await waiting(()=>claim(b,first.g));await a.query('commit')
 eq((await duplicate.result).result.reason,'already_consumed')
 eq(await value(c,'select count(*)::int as result from private.mugsy_attention_ledger where not shadow'),1)
 await b.query('begin');await b.query('update private.mugsy_preferences set paused_indefinitely=true where user_id=$1',[first.u])
 const paused=await waiting(()=>check(a,first.g,won.delivery));await b.query('commit')
 eq((await paused.result).result.eligible,false,'pause wins after claim before dispatch')
 eq(await value(c,'select dispatch_started_at as result from private.mugsy_opportunities where id=$1',[first.o]),null)
 const second=await seed(1502)
 await a.query('begin');await a.query('update private.mugsy_preferences set paused_indefinitely=true where user_id=$1',[second.u])
 const denied=await waiting(()=>claim(b,second.g));await a.query('commit')
 eq((await denied.result).result.reason,'paused','pause committed before claim blocks initial reservation')
 eq(await value(c,'select consumed_at as result from private.mugsy_owner_previews where id=$1',[second.g]),null)
 await a.query('update private.mugsy_preferences set paused_indefinitely=false where user_id=$1',[second.u])
 const claimed=await claim(a,second.g);eq(claimed.eligible,true)
 await a.query('begin');eq((await check(a,second.g,claimed.delivery)).eligible,true)
 const secondCheck=await waiting(()=>check(b,second.g,claimed.delivery));await a.query('commit')
 eq((await secondCheck.result).result.eligible,false,'only one fenced revalidation can authorize network dispatch')
 eq(await value(a,'select public.complete_mugsy_owner_preview_v1($1,$2,$3,\'succeeded\') as result',[second.g,claimed.delivery.claim_token,claimed.delivery.lease_version]),true)
 eq(await value(a,'select mugsy_enabled as result from private.mugsy_preferences where user_id=$1',[second.u]),false)
 eq(await value(a,'select logging_attempts as result from private.mugsy_attention_state where user_id=$1',[second.u]),0)
 // Exercise actual fatigue and episode queries with three diagnostic charges
 // across 21 days, one within seven days, none within 48 hours.
 const third=await seed(1503)
 await a.query("update private.mugsy_preferences set mugsy_enabled=true,consented_at=now(),holdout=false,created_at=now()-interval '30 days' where user_id=$1",[third.u])
 await a.query('insert into public.notification_preferences(user_id,push_enabled) values($1,true)',[third.u])
 for(const days of [4,10,16]){
  const o=crypto.randomUUID()
  await a.query(`insert into private.mugsy_opportunities(id,user_id,opportunity_key,kind,priority,scheduled_at,expires_at,preference_revision,status,deep_link,diagnostic)
    values($1::uuid,$2,$1::text,'second_memory',50,now(),now()+interval '1 hour',0,'accepted','mugshot://mugsy/log',true)`,[o,third.u])
  await a.query("insert into private.mugsy_attention_ledger(opportunity_id,user_id,kind,charged_at,outcome) values($1,$2,'second_memory',now()-make_interval(days=>$3),'accepted')",[o,third.u,days])
 }
 await a.query("update private.mugsy_delivery_control set mode='live'")
 eq(await value(a,"select private.mugsy_suppression_reason($1,'social_digest',now()) as result",[third.u]),null,'diagnostics never trigger fatigue pause')
 const normal=crypto.randomUUID()
 await a.query(`insert into private.mugsy_opportunities(id,user_id,opportunity_key,kind,priority,scheduled_at,expires_at,preference_revision,status,deep_link)
   values($1::uuid,$2,$1::text,'first_memory',50,now(),now()+interval '1 hour',0,'reserved','mugshot://mugsy/log')`,[normal,third.u])
 await a.query("insert into private.mugsy_attention_ledger(opportunity_id,user_id,kind,charged_at) values($1,$2,'first_memory',now())",[normal,third.u])
 eq(await value(a,"select private.mugsy_suppression_reason($1,'first_memory',now(),$2) as result",[third.u,normal]),null,'diagnostics never become an unanswered episode attempt')
 await a.query("update private.mugsy_delivery_control set mode='shadow'")
 // Registration rotation waits for the exact token snapshot captured by claim.
 const fourth=await seed(1504)
 await a.query('begin');const snapshot=await claim(a,fourth.g);eq(snapshot.eligible,true)
 const rotating=await waiting(()=>b.query("update public.user_devices set push_token=repeat('b',64) where id=$1",[fourth.d]))
 await a.query('commit');eq((await rotating.result).result.rowCount,1)
 eq((await check(a,fourth.g,snapshot.delivery)).eligible,false,'rotation committed after claim cancels dispatch')
 eq(await value(a,"select claimed_token_sha256=encode(sha256(convert_to(repeat('a',64),'UTF8')),'hex') as result from private.mugsy_owner_previews where id=$1",[fourth.g]),true)
 // If rotation wins after dispatch, UPDATE rechecks its token predicate after
 // waiting for registration and must preserve the replacement token binding.
 const fifth=await seed(1505),dispatched=await claim(a,fifth.g)
 eq((await check(a,fifth.g,dispatched.delivery)).eligible,true)
 await b.query('begin');await b.query("update public.user_devices set push_token=repeat('b',64) where id=$1",[fifth.d])
 const invalidated=await waiting(()=>value(a,"select public.complete_mugsy_owner_preview_v1($1,$2,$3,'unregistered') as result",[fifth.g,dispatched.delivery.claim_token,dispatched.delivery.lease_version]))
 await b.query('commit');eq((await invalidated.result).result,true)
 eq(await value(a,'select disabled_at as result from public.user_devices where id=$1',[fifth.d]),null,'old invalid-token receipt cannot disable new registration')
 eq(await value(a,'select to_jsonb(c) as result from private.mugsy_delivery_control c'),controlBefore)
 console.log(`Owner preview concurrency: ${checks} checks passed (three connections, one claim, pause orderings, one dispatch, fatigue/episode exclusion, concurrent token rotation).`)
}catch(error){console.error(error.message);if(error.where)console.error(error.where);process.exitCode=1}
finally{await Promise.allSettled([a.query('rollback'),b.query('rollback'),c.query('rollback')]);await Promise.allSettled([a.end(),b.end(),c.end()])}
