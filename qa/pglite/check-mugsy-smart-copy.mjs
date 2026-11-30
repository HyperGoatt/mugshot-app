import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import { mock } from 'node:test'
import { PGlite } from '@electric-sql/pglite'
import { createSmartCopyFixture } from './mugsy-smart-copy-fixture.mjs'
mock.timers.enable({ apis: ['Date'], now: Date.UTC(2026, 10, 30, 16) })
const db = new PGlite(), ids = n => `10000000-0000-4000-8000-${String(n).padStart(12,'0')}`
let checks=0, nextUser=3000
const eq=(a,b,m)=>{assert.deepEqual(a,b,m);checks++}
const value=async(sql,args=[])=>(await db.query(sql,args)).rows[0]?.result
const user=u=>db.query("select set_config('test.actor',$1,false),set_config('test.role','authenticated',false),set_config('request.headers','',false)",[u])
const service=()=>db.exec("select set_config('test.actor','',false),set_config('test.role','service_role',false),set_config('request.headers','',false)")
const seed=async({cap=2,region='US',memories=2,timezone='UTC',mode='live'}={})=>{
 const u=ids(++nextUser),d=ids(nextUser+10000)
 await db.query('insert into public.users(id,username) values($1,\'fixture\')',[u]);await user(u)
 await value('select public.get_mugsy_preferences_v1() as result')
 await db.query("update private.mugsy_preferences set timezone_name=$2,window_start_minute=0,window_end_minute=1440,mugsy_enabled=true,consented_at=now()-interval '40 days',holdout=false,created_at=now()-interval '40 days' where user_id=$1",[u,timezone])
 await db.query("insert into public.notification_preferences(user_id,push_enabled) values($1,true)",[u])
 await db.query("insert into public.user_devices(id,user_id,device_id,push_token,environment,last_seen_at,mugsy_baseline_ready) values($1,$2,$1,repeat('a',64),'sandbox',now(),true)",[d,u])
 if(cap===2) await value('select public.set_mugsy_device_capability_v2($1,$2,$3) as result',[d,timezone,region])
 else await value('select public.set_mugsy_device_capability_v1($1,$2,1) as result',[d,timezone])
 for(let i=0;i<memories;i++)await db.query("insert into public.visits(id,user_id,upload_state,created_at) values(gen_random_uuid(),$1,'complete',now()-make_interval(days=>$2))",[u,10+i*10])
 await service();await db.query("update private.mugsy_delivery_control set mode=$1,shadow_started_at=now()-interval '8 days',consecutive_failures=0,circuit_until=null",[mode])
 return{u,d}
}
const add=async(u,key='copy-'+crypto.randomUUID(),kind='return_memory',week=null)=>value(`select private.mugsy_add_opportunity($1,$2,$3,50,now()-interval '1 minute',now()+interval '2 hours','mugshot://mugsy/log',$4) as result`,[u,key,kind,week])
const claims=()=>db.query('select public.claim_mugsy_batch_v2(50) as result').then(r=>r.rows.map(r=>r.result))
const revalidate=(row,id,version=row.catalog_version)=>value('select public.revalidate_mugsy_delivery_v2($1,$2,$3,$4,$5) as result',[row.delivery_id,row.claim_token,row.lease_version,id,version])
const complete=(row,outcome='succeeded')=>value('select public.complete_mugsy_delivery_v2($1,$2,$3,$4) as result',[row.delivery_id,row.claim_token,row.lease_version,outcome])
const catalog=JSON.parse(await fs.readFile(new URL('../../supabase/functions/_shared/mugsy-copy-v2.json',import.meta.url),'utf8'))
const ordinary=catalog.templates.find(t=>t.family==='return_memory'&&!t.occasion_id)
try{
 await createSmartCopyFixture(db,{smart:!process.argv.includes('--red')})
 if(process.argv.includes('--red'))await value('select public.set_mugsy_device_capability_v2(gen_random_uuid(),\'UTC\',\'US\') as result')
 eq(await value('select count(*)::int as result from private.mugsy_copy_templates where catalog_version=2'),508)
 const seeded=(await db.query('select id,family,title,body,pose,asset,requires,destination,angle,theme,occasion_id from private.mugsy_copy_templates where catalog_version=2 order by id')).rows
 eq(seeded,catalog.templates.map(t=>({...t,occasion_id:t.occasion_id??null})).sort((a,b)=>a.id.localeCompare(b.id)),'SQL allowlist equals the exact reviewed canonical file')
 const owner=await seed();const o=await add(owner.u)
 const row=(await claims()).find(r=>r.delivery_id===o);eq(row.catalog_version,2);eq(row.shadow,false)
 const final=await revalidate(row,ordinary.id);eq(final.eligible,true);eq(final.dispatch_allowed,true)
 eq(final.copy.title,ordinary.title);eq(final.copy.asset,ordinary.asset)
 eq((await revalidate(row,ordinary.id)).eligible,false,'one lease cannot authorize duplicate dispatch')
 eq(await complete(row),true)
 await user(owner.u)
 const inbox=(await db.query('select * from public.list_activity_inbox_v1()')).rows.find(r=>r.event_id===o)
 eq(inbox.title,ordinary.title);eq(inbox.body,ordinary.body);eq(inbox.reminder_metadata.catalog_version,2);eq(inbox.reminder_metadata.asset_id,ordinary.asset)
 eq((await value('select public.get_mugsy_owner_data_v1() as result')).reminder_copy_uses.length,1)
  await service()
  const occasions=(tz,region,date)=>value('select private.mugsy_active_occasions($1,$2,$3) as result',[tz,region,date])
  eq(await occasions('UTC','US','2026-11-26T12:00Z'),['us_thanksgiving'])
  eq(await occasions('UTC','US','2027-11-25T12:00Z'),['us_thanksgiving'])
  eq(await occasions('UTC','US','2026-11-19T12:00Z'),[],'third Thursday never matches Thanksgiving')
  eq(await occasions('America/New_York',null,'2026-11-26T12:00Z'),[],'timezone never guesses country')
  eq(await occasions('UTC','GB','2026-09-29T12:00Z'),[])
  eq(await occasions('Asia/Tokyo',null,'2026-10-01T03:00Z'),['international_coffee_day'])
  eq(await occasions('America/Los_Angeles','US','2026-10-01T03:00Z'),[])
  eq(await occasions('invalid/zone','US','2026-10-01T03:00Z'),[])
  const legacy=await seed({cap:1});const legacyO=await add(legacy.u);const legacyRow=(await claims()).find(r=>r.delivery_id===legacyO)
  eq(legacyRow.catalog_version,1);eq((await revalidate(legacyRow,'return_memory_1')).copy.catalog_version,1)
  const shadow=await seed({mode:'shadow'});const shadowO=await add(shadow.u);const shadowRow=(await claims()).find(r=>r.delivery_id===shadowO)
  eq(shadowRow.shadow,true);eq(shadowRow.catalog_version,2)
  const shadowDecision=await revalidate(shadowRow,ordinary.id)
  eq(shadowDecision.eligible,true);eq(shadowDecision.dispatch_allowed,false)
  eq(await value('select dispatch_started_at as result from private.mugsy_opportunities where id=$1',[shadowO]),null)
  eq(await value('select shadow as result from private.mugsy_attention_ledger where opportunity_id=$1',[shadowO]),true)
  eq(await value('select count(*)::int as result from private.mugsy_copy_uses where occurrence_id=$1',[shadowO]),1)
  eq(await complete(shadowRow),false,'shadow decision is never finalized as a provider outcome')
  await user(shadow.u);eq((await db.query('select * from public.list_activity_inbox_v1()')).rows.length,0)
  await service();eq((await claims()).some(r=>r.delivery_id===shadowO),false,'selected shadow copy is not selected again')
  const capabilities=await seed({region:'gb'});await user(capabilities.u)
  eq(await value('select mugsy_region_code as result from public.user_devices where id=$1',[capabilities.d]),null,'unsupported regional calendars stay unknown')
  const prefsBefore=await value('select mugsy_enabled as result from private.mugsy_preferences where user_id=$1',[capabilities.u])
  eq(await value('select public.set_mugsy_device_capability_v2($1,\'UTC\',\'US\') as result',[ids(99999)]),false)
  await assert.rejects(value('select public.set_mugsy_device_capability_v2($1,\'invalid/zone\',\'US\') as result',[capabilities.d]),e=>e.code==='22023');checks++
  eq(await value('select mugsy_enabled as result from private.mugsy_preferences where user_id=$1',[capabilities.u]),prefsBefore,'capability changes do not alter consent')
  await db.query("select set_config('request.headers',$1,false)",[JSON.stringify({'x-mugshot-account-id':owner.u})])
  await assert.rejects(value('select public.set_mugsy_device_capability_v2($1,\'UTC\',\'US\') as result',[capabilities.d]),e=>e.code==='42501');checks++
  await service()
  // Owner-bound allowlists and factual families are enforced at the final
  // boundary even if a worker proposes a valid but inappropriate template.
  for(const [id,version,reason] of [['home_memory_1',2,'template_invalid'],['unreviewed_999',2,'template_invalid'],[ordinary.id,1,'catalog_capability_changed']]){
    const account=await seed();const idO=await add(account.u);const r=(await claims()).find(r=>r.delivery_id===idO)
    eq((await revalidate(r,id,version)).reason,reason)
    eq(await value('select dispatch_started_at as result from private.mugsy_opportunities where id=$1',[idO]),null)
  }
  for(const kind of ['photo_memory','repeat_memory']){
    const account=await seed();const idO=await add(account.u,undefined,kind);const r=(await claims()).find(r=>r.delivery_id===idO)
    eq((await revalidate(r,kind+'_1')).reason,'unsupported_facts','reviewed bank never invents unsupported product evidence')
  }
  // Copy-use history is independent of opportunity creation/cleanup. Exact
  // copy remains unavailable for the full 90 days from actual use.
  const novelty=await seed();const oldUse=crypto.randomUUID()
  await db.query(`insert into private.mugsy_opportunities(id,user_id,opportunity_key,kind,priority,scheduled_at,expires_at,
    preference_revision,status,template_id,deep_link,created_at,dispatch_started_at)
    values($1::uuid,$2,$1::text,'return_memory',50,now()-interval '100 days',now()-interval '99 days',0,'accepted',$3,'mugshot://mugsy/log',now()-interval '100 days',now()-interval '89 days')`,[oldUse,novelty.u,ordinary.id])
  await db.query(`insert into private.mugsy_copy_uses(occurrence_id,user_id,catalog_version,template_id,family,exact_sha256,angle,used_at,shadow)
    select $1,$2,2,id,family,exact_sha256,angle,now()-interval '89 days',false from private.mugsy_copy_templates where catalog_version=2 and id=$3`,[oldUse,novelty.u,ordinary.id])
  await value('select public.enqueue_mugsy_opportunities_v1() as result')
  eq(await value('select count(*)::int as result from private.mugsy_opportunities where id=$1',[oldUse]),0)
  eq(await value('select count(*)::int as result from private.mugsy_copy_uses where occurrence_id=$1',[oldUse]),1)
  const novelO=await add(novelty.u);const novelRow=(await claims()).find(r=>r.delivery_id===novelO)
  eq(novelRow.used_template_ids.includes(ordinary.id),true)
  eq((await revalidate(novelRow,ordinary.id)).reason,'exact_copy_cooldown')
  await db.query("update private.mugsy_copy_uses set used_at=now()-interval '90 days' where occurrence_id=$1",[oldUse])
  await db.query('update private.mugsy_opportunities set device_record_id=$2 where id=$1',[novelO,novelty.d])
  eq((await value('select private.mugsy_copy_claim_json(q,false) as result from private.mugsy_opportunities q where id=$1',[novelO])).used_template_ids.includes(ordinary.id),false,'exact 90-day boundary releases novelty without an early creation-clock prune')
  mock.timers.setTime(Date.UTC(2026,10,30,16,0,1));await value('select public.enqueue_mugsy_opportunities_v1() as result')
  eq(await value('select count(*)::int as result from private.mugsy_copy_uses where occurrence_id=$1',[oldUse]),0)
  mock.timers.setTime(Date.UTC(2026,10,30,16))
  const angleAccount=await seed(),sameAngle=catalog.templates.find(t=>t.family==='return_memory'&&!t.occasion_id&&t.id!==ordinary.id&&t.angle===ordinary.angle)
  eq(Boolean(sameAngle),true)
  await db.query(`insert into private.mugsy_copy_uses(occurrence_id,user_id,catalog_version,template_id,family,exact_sha256,angle,used_at,shadow)
    select gen_random_uuid(),$1,2,id,family,exact_sha256,angle,now()-interval '29 days',false from private.mugsy_copy_templates where catalog_version=2 and id=$2`,[angleAccount.u,ordinary.id])
  const angleO=await add(angleAccount.u);const angleRow=(await claims()).find(r=>r.delivery_id===angleO)
  eq((await revalidate(angleRow,sameAngle.id)).reason,'angle_cooldown')
  const matureAngle=await seed()
  await db.query(`insert into private.mugsy_copy_uses(occurrence_id,user_id,catalog_version,template_id,family,exact_sha256,angle,used_at,shadow)
    select gen_random_uuid(),$1,2,id,family,exact_sha256,angle,now()-interval '30 days',false from private.mugsy_copy_templates where catalog_version=2 and id=$2`,[matureAngle.u,ordinary.id])
  const matureO=await add(matureAngle.u);const matureRow=(await claims()).find(r=>r.delivery_id===matureO)
  eq((await revalidate(matureRow,sameAngle.id)).eligible,true,'different exact message can reuse a semantic angle after 30 days')
  // Reflection IDs/text are unchanged, so their existing 28-day rotation
  // crosses catalog upgrades rather than pretending to be a new message.
  const weekly=await seed();await db.query(`insert into public.user_reflection_preferences(user_id,delivery_activated,reflection_reminders) values($1,true,true)`,[weekly.u])
  await db.query("insert into public.visits(id,user_id,upload_state,created_at) values(gen_random_uuid(),$1,'complete',now()-interval '2 days')",[weekly.u])
  await db.query(`insert into private.mugsy_copy_uses(occurrence_id,user_id,catalog_version,template_id,family,exact_sha256,used_at,shadow)
    select gen_random_uuid(),$1,1,id,family,exact_sha256,now()-interval '27 days',false from private.mugsy_copy_templates where catalog_version=1 and id='weekly_pour_1'`,[weekly.u])
  const weekO=await add(weekly.u,undefined,'weekly_pour','2026-11-29T23:00Z');const weekRow=(await claims()).find(r=>r.delivery_id===weekO)
  eq(weekRow.used_template_ids.includes('weekly_pour_1'),true)
  eq((await revalidate(weekRow,'weekly_pour_1')).reason,'copy_cooldown')
  const matureWeek=await seed();await db.query('insert into public.user_reflection_preferences(user_id,delivery_activated,reflection_reminders) values($1,true,true)',[matureWeek.u])
  await db.query("insert into public.visits(id,user_id,upload_state,created_at) values(gen_random_uuid(),$1,'complete',now()-interval '2 days')",[matureWeek.u])
  await db.query(`insert into private.mugsy_copy_uses(occurrence_id,user_id,catalog_version,template_id,family,exact_sha256,used_at,shadow)
    select gen_random_uuid(),$1,1,id,family,exact_sha256,now()-interval '28 days',false from private.mugsy_copy_templates where catalog_version=1 and id='weekly_pour_1'`,[matureWeek.u])
  const matureWeekO=await add(matureWeek.u,undefined,'weekly_pour','2026-11-29T23:00Z');const matureWeekRow=(await claims()).find(r=>r.delivery_id===matureWeekO)
  eq((await revalidate(matureWeekRow,'weekly_pour_1')).eligible,true,'unchanged reflection copy retains its existing 28-day cadence across catalog upgrade')
  const digest=await seed();const activity=await value("insert into public.activity_events(recipient_id,actor_user_id,kind,title,body,deep_link) values($1,$2,'like','Fixture','Fixture','mugshot://activity') returning id as result",[digest.u,owner.u])
  const digestO=await add(digest.u,undefined,'social_digest')
  await db.query('insert into private.mugsy_opportunity_activity(opportunity_id,activity_event_id) values($1,$2)',[digestO,activity])
  const digestRow=(await claims()).find(r=>r.delivery_id===digestO)
  eq(digestRow.catalog_version,1,'capability2 does not change factual social digest catalog')
  eq((await revalidate(digestRow,'social_digest_1')).eligible,true)
  eq(await complete(digestRow),true)
  eq(await value('select count(*)::int as result from public.activity_events where id=$1',[activity]),1,'underlying Activity is preserved')
  // Definite failures retry the frozen copy and original reservation. A token
  // rotation after dispatch cannot disable a new token on the same binding.
  const retry=await seed();const retryO=await add(retry.u);let retryRow=(await claims()).find(r=>r.delivery_id===retryO)
  eq((await revalidate(retryRow,ordinary.id)).eligible,true);eq(await complete(retryRow,'retryable'),true)
  await db.query("update private.mugsy_opportunities set available_at=now()-interval '1 second' where id=$1",[retryO])
  retryRow=(await claims()).find(r=>r.delivery_id===retryO)
  eq(retryRow.frozen_copy.id,ordinary.id);eq((await revalidate(retryRow,sameAngle.id)).reason,'frozen_copy_changed')
  const rotated=await seed();const rotatedO=await add(rotated.u);const rotatedRow=(await claims()).find(r=>r.delivery_id===rotatedO)
  eq((await revalidate(rotatedRow,ordinary.id)).eligible,true)
  await db.query("update public.user_devices set push_token=repeat('b',64) where id=$1",[rotated.d])
  eq(await complete(rotatedRow,'unregistered'),true)
  eq(await value('select disabled_at as result from public.user_devices where id=$1',[rotated.d]),null)
  const beforeRotation=await seed();const beforeRotationO=await add(beforeRotation.u);const beforeRotationRow=(await claims()).find(r=>r.delivery_id===beforeRotationO)
  await db.query("update public.user_devices set push_token=repeat('b',64) where id=$1",[beforeRotation.d])
  eq((await revalidate(beforeRotationRow,ordinary.id)).reason,'device_token_changed')
  const tzChanged=await seed();const tzO=await add(tzChanged.u);const tzRow=(await claims()).find(r=>r.delivery_id===tzO)
  await db.query("update public.user_devices set mugsy_timezone_name='Asia/Tokyo' where id=$1",[tzChanged.d])
  eq((await revalidate(tzRow,ordinary.id)).reason,'timezone_missing_or_changed','copy uses the same validated timezone as account attention policy')
  // Existing nearby permits and logging invitations share exactly two logging
  // slots; holiday/creative selection cannot add an extra opportunity.
  const shared=await seed();const priorNearby=crypto.randomUUID()
  await db.query(`insert into private.mugsy_opportunities(id,user_id,opportunity_key,kind,priority,scheduled_at,expires_at,preference_revision,status,deep_link)
    values($1::uuid,$2,$1::text,'nearby',70,now()-interval '3 days',now()-interval '2 days',0,'accepted','mugshot://mugsy/journal')`,[priorNearby,shared.u])
  await db.query("insert into private.mugsy_attention_ledger(opportunity_id,user_id,kind,charged_at,outcome) values($1,$2,'nearby',now()-interval '3 days','accepted')",[priorNearby,shared.u])
  const sharedO=await add(shared.u);const sharedRow=(await claims()).find(r=>r.delivery_id===sharedO)
  eq((await revalidate(sharedRow,ordinary.id)).eligible,true);eq(await complete(sharedRow),true)
  mock.timers.setTime(Date.UTC(2026,11,2,17));await user(shared.u)
  const permit=await value('select public.request_mugsy_nearby_permit_v1($1,gen_random_uuid()) as result',[shared.d])
  eq(permit.allowed,false);eq(permit.reason,'logging_budget')
  eq(await value("select count(*)::int as result from private.mugsy_attention_ledger where user_id=$1 and kind in ('nearby','return_memory')",[shared.u]),2)
  mock.timers.setTime(Date.UTC(2026,10,30,16));await service()
  // Current day/region and the original local midnight are rechecked after the
  // opportunity was chosen; travel never retargets a frozen holiday message.
  mock.timers.setTime(Date.UTC(2026,11,31,23,58))
  const holiday=await seed();const holidayCopy=catalog.templates.find(t=>t.occasion_id==='new_years_eve')
  const holidayO=await add(holiday.u);let holidayRow=(await claims()).find(r=>r.delivery_id===holidayO)
  eq(holidayRow.active_occasion_ids.includes('new_years_eve'),true)
  const holidayFinal=await revalidate(holidayRow,holidayCopy.id)
  eq(holidayFinal.eligible,true);eq(holidayFinal.expires_at,'2027-01-01T00:00:00+00:00')
  eq(await complete(holidayRow,'retryable'),true)
  await db.query("update private.mugsy_opportunities set available_at=now()-interval '1 second' where id=$1",[holidayO])
  holidayRow=(await claims()).find(r=>r.delivery_id===holidayO)
  await db.query("update public.user_devices set mugsy_region_code=null where id=$1",[holiday.d])
  eq((await revalidate(holidayRow,holidayCopy.id)).reason,'occasion_expired','changed context cannot silently retarget a frozen seasonal reminder')
  const late=await seed();const lateO=await add(late.u);const lateRow=(await claims()).find(r=>r.delivery_id===lateO)
  mock.timers.setTime(Date.UTC(2027,0,1,0,1))
  eq((await revalidate(lateRow,holidayCopy.id)).reason,'occasion_unavailable','crossing local midnight after claim suppresses stale holiday text')
  eq(await value('select dispatch_started_at as result from private.mugsy_opportunities where id=$1',[lateO]),null)
  mock.timers.setTime(Date.UTC(2026,9,31,12));const regional=await seed();const regionalO=await add(regional.u);const regionalRow=(await claims()).find(r=>r.delivery_id===regionalO)
  await db.query('update public.user_devices set mugsy_region_code=null where id=$1',[regional.d])
  eq((await revalidate(regionalRow,catalog.templates.find(t=>t.occasion_id==='halloween').id)).reason,'occasion_unavailable','unknown region cannot receive US occasion copy')
  mock.timers.setTime(Date.UTC(2026,10,30,16))
  for(const [date,expected] of [[Date.UTC(2026,2,8,5,30),'2026-03-09T04:00:00+00:00'],[Date.UTC(2026,10,1,4,30),'2026-11-02T05:00:00+00:00']]){
    mock.timers.setTime(date);const dst=await seed({timezone:'America/New_York'});const dstO=await add(dst.u)
    const context=await value('select private.mugsy_copy_claim_json(q,true) as result from private.mugsy_opportunities q where id=$1',[dstO])
    // This helper normally receives the bound device set by claim.
    await db.query('update private.mugsy_opportunities set device_record_id=$2 where id=$1',[dstO,dst.d])
    eq((await value('select private.mugsy_copy_claim_json(q,true) as result from private.mugsy_opportunities q where id=$1',[dstO])).occasion_expires_at,expected)
  }
  mock.timers.setTime(Date.UTC(2026,10,30,16))
  for(const [signature,role,allowed] of [
    ['public.set_mugsy_device_capability_v2(uuid,text,text)','authenticated',true],['public.claim_mugsy_batch_v2(integer,boolean)','authenticated',false],
    ['public.revalidate_mugsy_delivery_v2(uuid,uuid,bigint,text,integer)','anon',false],['public.complete_mugsy_delivery_v2(uuid,uuid,bigint,text,text,integer)','authenticated',false]]){
    eq(await value('select has_function_privilege($1,$2,\'execute\') as result',[role,signature]),allowed)
  }
  for(const table of ['mugsy_copy_templates','mugsy_copy_artwork','mugsy_copy_occasions','mugsy_copy_uses']){
    eq(await value('select has_table_privilege(\'authenticated\',$1,\'select\') as result',['private.'+table]),false)
    eq(await value('select relrowsecurity as result from pg_class where oid=$1::regclass',['private.'+table]),true)
  }
 console.log(`PASS: ${checks} smart-copy contracts`)
}catch(error){console.error(error.stack,error.position,error.internalPosition);if(error.where)console.error(error.where);process.exitCode=1}
finally{await db.close();mock.timers.reset()}
