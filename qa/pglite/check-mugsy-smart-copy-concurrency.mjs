import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import pg from 'pg'
import { createSmartCopyFixture } from './mugsy-smart-copy-fixture.mjs'
const host=process.env.MUGSY_SMART_COPY_TEST_SOCKET
if(!host?.startsWith('/tmp/mugsy-groups-pg-socket-'))throw new Error('Explicit disposable smart-copy Unix socket required')
const config={host,port:55484,database:'mugsy_smart_copy_contracts',application_name:'mugsy-disposable-smart-copy'}
const a=new pg.Client(config),b=new pg.Client(config),c=new pg.Client(config)
let checks=0,n=5000
const ids=x=>`10000000-0000-4000-8000-${String(x).padStart(12,'0')}`
const eq=(x,y,m)=>{assert.deepEqual(x,y,m);checks++}
const value=async(client,sql,args=[])=>(await client.query(sql,args)).rows[0]?.result
const actor=(client,u='')=>client.query("select set_config('test.actor',$1,false),set_config('test.role',$2,false),set_config('request.headers','',false)",[u,u?'authenticated':'service_role'])
const claim=client=>client.query('select public.claim_mugsy_batch_v2(50) as result').then(r=>r.rows.map(r=>r.result))
const check=(client,row,id='return_memory_1')=>value(client,'select public.revalidate_mugsy_delivery_v2($1,$2,$3,$4,2) as result',[row.delivery_id,row.claim_token,row.lease_version,id])
const waiting=async fn=>{let done=false;const result=fn().then(result=>({result})).catch(error=>({error})).finally(()=>{done=true});await new Promise(resolve=>setTimeout(resolve,80));eq(done,false,'competing transaction waits for account/device state');return{result}}
const seed=async()=>{
 const u=ids(++n),d=ids(n+10000)
 await a.query('insert into public.users(id,username) values($1,\'fixture\')',[u]);await actor(a,u);await value(a,'select public.get_mugsy_preferences_v1() as result')
 await a.query("update private.mugsy_preferences set timezone_name='UTC',window_start_minute=0,window_end_minute=1440,mugsy_enabled=true,consented_at=now()-interval '40 days',holdout=false,created_at=now()-interval '40 days' where user_id=$1",[u])
 await a.query('insert into public.notification_preferences(user_id,push_enabled) values($1,true)',[u])
 await a.query("insert into public.user_devices(id,user_id,device_id,push_token,environment,last_seen_at,mugsy_baseline_ready) values($1,$2,$1,repeat('a',64),'sandbox',now(),true)",[d,u])
 await value(a,"select public.set_mugsy_device_capability_v2($1,'UTC','US') as result",[d])
 for(const days of [10,20])await a.query("insert into public.visits(id,user_id,upload_state,created_at) values(gen_random_uuid(),$1,'complete',now()-make_interval(days=>$2))",[u,days])
 await actor(a);await a.query("update private.mugsy_delivery_control set mode='live',shadow_started_at=now()-interval '8 days',consecutive_failures=0,circuit_until=null")
 const o=await value(a,"select private.mugsy_add_opportunity($1,gen_random_uuid()::text,'return_memory',50,now()-interval '1 minute',now()+interval '2 hours','mugshot://mugsy/log') as result",[u])
 return{u,d,o}
}
const priorNearby=async user=>{
 const id=crypto.randomUUID()
 await a.query(`insert into private.mugsy_opportunities(id,user_id,opportunity_key,kind,priority,scheduled_at,expires_at,preference_revision,status,deep_link)
 values($1::uuid,$2,$1::text,'nearby',70,now()-interval '3 days',now()-interval '2 days',0,'accepted','mugshot://mugsy/journal')`,[id,user])
 await a.query("insert into private.mugsy_attention_ledger(opportunity_id,user_id,kind,charged_at,outcome) values($1,$2,'nearby',now()-interval '3 days','accepted')",[id,user])
}
try{
 await Promise.all([a.connect(),b.connect(),c.connect()])
 eq(await value(a,'select current_database() as result'),config.database)
 eq((await a.query('show listen_addresses')).rows[0].listen_addresses,'','cluster has no TCP listener')
 await a.query('drop schema if exists private cascade;drop schema if exists auth cascade;drop schema public cascade;create schema public;')
 const adapter={query:(...args)=>a.query(...args),exec:sql=>a.query(sql.replaceAll(/create role (anon|authenticated|service_role);/g,(_,r)=>`do $$begin if not exists(select 1 from pg_roles where rolname='${r}') then create role ${r};end if;end$$;`))}
 await createSmartCopyFixture(adapter);for(const client of [a,b,c])await actor(client)
 // One prior Nearby interruption leaves only one logging slot. Either worker
 // may win it; a simultaneous local permit cannot overspend that allowance.
 const first=await seed();await priorNearby(first.u)
 await a.query('begin');const firstRow=(await claim(a)).find(r=>r.delivery_id===first.o);eq(Boolean(firstRow),true)
 await actor(b,first.u)
 const nearby=await waiting(()=>value(b,'select public.request_mugsy_nearby_permit_v1($1,gen_random_uuid()) as result',[first.d]))
 await a.query('commit');eq((await nearby.result).result.allowed,false)
 eq(await value(c,"select count(*)::int as result from private.mugsy_attention_ledger where user_id=$1 and kind in ('nearby','return_memory')",[first.u]),2)
 const second=await seed();await priorNearby(second.u);await actor(a,second.u);await actor(b)
 await a.query('begin');eq((await value(a,'select public.request_mugsy_nearby_permit_v1($1,gen_random_uuid()) as result',[second.d])).allowed,true)
 const logging=await waiting(()=>claim(b));await a.query('commit')
 eq((await logging.result).result.some(r=>r.delivery_id===second.o),false)
 eq(await value(c,"select count(*)::int as result from private.mugsy_attention_ledger where user_id=$1 and kind in ('nearby','return_memory')",[second.u]),2)
 const third=await seed();await actor(b)
 await a.query('begin');const won=(await claim(a)).find(r=>r.delivery_id===third.o);eq(won.catalog_version,2)
 const duplicate=await waiting(()=>claim(b));await a.query('commit')
 eq((await duplicate.result).result.some(r=>r.delivery_id===third.o),false)
 eq(await value(c,'select count(*)::int as result from private.mugsy_attention_ledger where opportunity_id=$1',[third.o]),1)
 await a.query('begin');eq((await check(a,won)).dispatch_allowed,true)
 const secondValidation=await waiting(()=>check(b,won));await a.query('commit')
 eq((await secondValidation.result).result.eligible,false,'only one validator can authorize a lease')
 eq(await value(c,'select count(*)::int as result from private.mugsy_copy_uses where occurrence_id=$1',[third.o]),1)
 await c.query('begin');await c.query("update public.user_devices set push_token=repeat('b',64) where id=$1",[third.d])
 const oldToken=await waiting(()=>value(a,"select public.complete_mugsy_delivery_v2($1,$2,$3,'unregistered') as result",[third.o,won.claim_token,won.lease_version]))
 await c.query('commit');eq((await oldToken.result).result,true)
 eq(await value(c,'select disabled_at as result from public.user_devices where id=$1',[third.d]),null,'old-token failure preserves replacement token')
 const fourth=await seed();const claimed=(await claim(a)).find(r=>r.delivery_id===fourth.o)
 await c.query('begin');await c.query("update public.user_devices set push_token=repeat('b',64) where id=$1",[fourth.d])
 const changed=await waiting(()=>check(b,claimed));await c.query('commit')
 eq((await changed.result).result.reason,'device_token_changed')
 eq(await value(c,'select dispatch_started_at as result from private.mugsy_opportunities where id=$1',[fourth.o]),null)
 const fifth=await seed()
 eq((await a.query('select public.claim_mugsy_batch_v2(50,true) as result')).rows.length,0,'missing-APNs shadow-only caller cannot reserve in live mode')
 eq(await value(a,'select status as result from private.mugsy_opportunities where id=$1',[fifth.o]),'candidate')
 await a.query("update private.mugsy_delivery_control set mode='shadow'")
 const shadow=(await claim(a)).find(r=>r.delivery_id===fifth.o);eq(shadow.shadow,true)
 eq((await check(a,shadow)).dispatch_allowed,false)
 eq(await value(a,'select dispatch_started_at as result from private.mugsy_opportunities where id=$1',[fifth.o]),null)
 // A controlled local calendar fixture proves that final validation reads
 // current region instead of trusting holiday IDs returned in the claim.
 await a.query("update private.mugsy_copy_occasions set rule=jsonb_build_object('kind','fixed','month',extract(month from clock_timestamp() at time zone 'UTC')::integer,'day',extract(day from clock_timestamp() at time zone 'UTC')::integer) where id='halloween'")
 const regional=await seed();const regionRow=(await claim(a)).find(r=>r.delivery_id===regional.o)
 const holidayID=await value(a,"select id as result from private.mugsy_copy_templates where catalog_version=2 and occasion_id='halloween' order by id limit 1")
 eq(regionRow.active_occasion_ids.includes('halloween'),true)
 await a.query('update public.user_devices set mugsy_region_code=null where id=$1',[regional.d])
 eq((await check(a,regionRow,holidayID)).reason,'occasion_unavailable')
 console.log(`Smart-copy concurrency: ${checks} checks passed (three connections, shared logging/Nearby budget, duplicate claims/dispatch, token rotation, shadow and region checks).`)
}catch(error){console.error(error.message);if(error.where)console.error(error.where);process.exitCode=1}
finally{await Promise.allSettled([a.query('rollback'),b.query('rollback'),c.query('rollback')]);await Promise.allSettled([a.end(),b.end(),c.end()])}
