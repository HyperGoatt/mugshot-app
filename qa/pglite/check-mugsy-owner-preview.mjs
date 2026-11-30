import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import { mock } from 'node:test'
import { PGlite } from '@electric-sql/pglite'
import { createActivityInboxFixture, inboxMigration } from './activity-inbox-fixture.mjs'
mock.timers.enable({ apis: ['Date'], now: Date.UTC(2026, 10, 30, 16) })
export const richMigration = '20261130182037_mugsy_rich_owner_preview_v1.sql'
const db = new PGlite()
const ids = n => `10000000-0000-4000-8000-${String(n).padStart(12, '0')}`
const owner = ids(501), device = ids(601), grant = ids(701), occurrence = ids(801)
const nonce = 'a'.repeat(64)
let checks = 0
const eq = (a, b, m) => { assert.deepEqual(a, b, m); checks++ }
const value = async (sql, params = []) => (await db.query(sql, params)).rows[0]?.result
const user = actor => db.query("select set_config('test.actor',$1,false),set_config('test.role','authenticated',false),set_config('request.headers','',false)", [actor])
const service = () => db.exec("select set_config('test.actor','',false),set_config('test.role','service_role',false),set_config('request.headers','',false)")
const claim = (g = grant, n = nonce) => value('select public.claim_mugsy_owner_preview_v1($1,$2) as result', [g, n])
const revalidate = (g, row, token = row.claim_token) => value('select public.revalidate_mugsy_owner_preview_v1($1,$2,$3) as result', [g, token, row.lease_version])
const complete = (g, row, outcome) => value('select public.complete_mugsy_owner_preview_v1($1,$2,$3,$4) as result', [g, row.claim_token, row.lease_version, outcome])
const seed = async (u, d, g, o, n = nonce) => {
  await db.query('insert into public.users(id,username) values($1,\'internal\')', [u])
  await user(u); await value('select public.get_mugsy_preferences_v1() as result')
  await db.query("update private.mugsy_preferences set timezone_name='UTC',window_start_minute=0,window_end_minute=1440 where user_id=$1", [u])
  await db.query(`insert into public.user_devices(id,user_id,device_id,push_token,environment,last_seen_at,mugsy_capability_version)
    values($1,$2,$1,repeat('a',64),'sandbox',now(),1)`, [d, u])
  await db.query(`insert into private.mugsy_owner_previews(id,user_id,device_record_id,installation_id,environment,occurrence_id,
    template_id,nonce_sha256,preference_revision,internal_only,requested_consent_at,os_permission_confirmed_at,expires_at)
    values($1,$2,$3,$3,'sandbox',$4,'second_memory_1',encode(sha256(convert_to($5,'UTF8')),'hex'),0,true,now(),now(),now()+interval '10 minutes')`, [g,u,d,o,n])
  await service()
}
const ledger = async (kind, days, shadow = false) => {
  const o = crypto.randomUUID()
  await db.query(`insert into private.mugsy_opportunities(id,user_id,opportunity_key,kind,priority,scheduled_at,expires_at,preference_revision,status,deep_link)
    values($1::uuid,$2,$1::text,$3,50,now(),now()+interval '1 hour',0,'accepted','mugshot://mugsy/log')`, [o,owner,kind])
  await db.query(`insert into private.mugsy_attention_ledger(opportunity_id,user_id,kind,charged_at,shadow,outcome)
    values($1,$2,$3,now()-make_interval(days=>$4),$5,'accepted')`, [o,owner,kind,days,shadow])
}
try {
  await createActivityInboxFixture(db)
  await db.exec(await fs.readFile(new URL('../../supabase/migrations/' + inboxMigration, import.meta.url), 'utf8'))
  if (!process.argv.includes('--red')) await db.exec(await fs.readFile(new URL('../../supabase/migrations/' + richMigration, import.meta.url), 'utf8'))
  if (process.argv.includes('--red')) await claim()
  await db.exec("update private.mugsy_delivery_control set mode='shadow',shadow_started_at=now()-interval '5 days'")
  await seed(owner,device,grant,occurrence)
  const prefsBefore = await value('select to_jsonb(p) as result from private.mugsy_preferences p where user_id=$1', [owner])
  const controlBefore = await value('select to_jsonb(c) as result from private.mugsy_delivery_control c')
  await user(owner)
  await assert.rejects(claim(), e => e.code === '42501'); checks++
  await service()
  eq((await claim(grant, 'b'.repeat(64))).reason, 'grant_unavailable')
  eq((await claim(grant, 'short')).eligible, false)
  eq(await value('select consumed_at as result from private.mugsy_owner_previews where id=$1', [grant]), null)
  await db.query('update private.mugsy_preferences set paused_indefinitely=true where user_id=$1', [owner])
  eq((await claim()).reason, 'paused'); await db.query('update private.mugsy_preferences set paused_indefinitely=false where user_id=$1', [owner])
  await db.exec("update private.mugsy_delivery_control set mode='off'"); eq((await claim()).reason, 'shadow_required')
  await db.exec("update private.mugsy_delivery_control set mode='shadow'")
  await db.query("update public.user_devices set environment='production' where id=$1", [device]); eq((await claim()).reason, 'device_unavailable')
  await db.query("update public.user_devices set environment='sandbox',disabled_at=now() where id=$1", [device]); eq((await claim()).reason, 'device_unavailable')
  await db.query('update public.user_devices set disabled_at=null where id=$1', [device])
  await db.query('update private.mugsy_preferences set revision=1 where user_id=$1', [owner]); eq((await claim()).reason, 'preferences_changed')
  await db.query('update private.mugsy_preferences set revision=0 where user_id=$1', [owner])
  await db.query("update private.mugsy_attention_state set active_until=now()+interval '1 minute' where user_id=$1", [owner]); eq((await claim()).reason, 'currently_active')
  await db.query('update private.mugsy_attention_state set active_until=null where user_id=$1', [owner])
  await db.query("insert into private.mugsy_direct_receipts(activity_event_id,user_id,kind,thread_key) values(gen_random_uuid(),$1,'comment','fixture')", [owner])
  eq((await claim()).reason, 'recent_direct_activity'); await db.exec('delete from private.mugsy_direct_receipts')
  await ledger('return_memory',3); await ledger('return_memory',6)
  eq((await claim()).reason, 'logging_budget', 'diagnostic must respect real logging allowance even in SHADOW')
  await db.exec('delete from private.mugsy_attention_ledger')
  await ledger('weekly_pour',3); await ledger('weekly_pour',4); await ledger('weekly_pour',5)
  eq((await claim()).reason, 'weekly_budget', 'real ledger, not hypothetical shadow ledger, controls test allowance')
  await db.exec('delete from private.mugsy_attention_ledger')
  await ledger('weekly_pour',0); eq((await claim()).reason, 'spacing')
  await db.exec('delete from private.mugsy_attention_ledger')
  await db.query("update private.mugsy_preferences set pace='light' where user_id=$1", [owner]); await ledger('weekly_pour',3)
  eq((await claim()).reason, 'weekly_budget'); await db.exec('delete from private.mugsy_attention_ledger')
  await db.query("update private.mugsy_preferences set pace='standard' where user_id=$1", [owner])
  for(let i=0;i<3;i++) await ledger('weekly_pour',0,true)
  const first = await claim(); eq(first.eligible, true, 'one-time requested consent works while ongoing Mugsy is OFF')
  eq((await claim()).reason, 'already_consumed')
  eq(await value('select count(*)::int as result from private.mugsy_attention_ledger where not shadow'), 1)
  eq(await value('select to_jsonb(p) as result from private.mugsy_preferences p where user_id=$1', [owner]), prefsBefore)
  eq(await value('select to_jsonb(c) as result from private.mugsy_delivery_control c'), controlBefore)
  eq(await value('select logging_attempts as result from private.mugsy_attention_state where user_id=$1', [owner]), 0)
  await db.query('update private.mugsy_preferences set paused_indefinitely=true where user_id=$1', [owner])
  eq((await revalidate(grant, first.delivery)).eligible, false, 'pause wins after claim but before dispatch')
  eq(await value('select dispatch_started_at as result from private.mugsy_opportunities where id=$1', [occurrence]), null)
  eq(await value('select outcome as result from private.mugsy_attention_ledger where opportunity_id=$1', [occurrence]), 'cancelled')
  for (const [n, outcome] of [[502,'unknown'],[503,'succeeded']]) {
    const u=ids(n),d=ids(n+100),g=ids(n+200),o=ids(n+300)
    await seed(u,d,g,o)
    const granted=await claim(g); eq(granted.eligible,true)
    eq((await revalidate(g,granted.delivery,crypto.randomUUID())).eligible,false)
    eq((await revalidate(g,granted.delivery)).eligible,true)
    eq((await revalidate(g,granted.delivery)).eligible,false,'a consumed dispatch cannot be sent twice')
    eq(await complete(g,granted.delivery,outcome),true)
    eq(await complete(g,granted.delivery,outcome),false,'completion fencing is preserved')
    eq((await claim(g)).reason,'already_consumed')
    eq(await value('select count(*)::int as result from private.mugsy_attention_ledger where opportunity_id=$1', [o]),1)
    await user(u)
    const rows=(await db.query('select * from public.list_activity_inbox_v1()')).rows
    eq(rows.some(r=>r.event_id===o),outcome==='succeeded','only real provider acceptance creates genuine diagnostic inbox history')
    const intent=await value('select public.get_mugsy_notification_intent_v1($1) as result',[o])
    eq(intent.deep_link,'mugshot://mugsy/log')
    await service()
    await db.query("update private.mugsy_opportunities set status='processing',claimed_at=now()-interval '3 minutes' where id=$1",[o])
    await value('select public.enqueue_mugsy_opportunities_v1() as result')
    eq(await value('select status as result from private.mugsy_opportunities where id=$1',[o]),'processing','normal cron cannot touch a crashed diagnostic lease')
    await db.query("update private.mugsy_opportunities set status='reserved' where id=$1",[o])
    const claimed=(await db.query('select * from public.claim_mugsy_batch_v1()')).rows
    eq(claimed.some(r=>r.delivery_id===o),false,'normal worker can never reclaim a preview')
    await db.query("update private.mugsy_opportunities set status=$2 where id=$1",[o,outcome==='succeeded'?'accepted':'unknown'])
  }
  const report=await value('select public.mugsy_operator_report_v1() as result')
  eq(report.decisions.some(r=>r.reason==='internal_owner_preview'),false,'diagnostic sends stay outside normal sender counts')
  eq(report.internal_owner_previews.reduce((n,r)=>n+r.count,0),3)
  await db.exec("update private.mugsy_preferences set experiment_enrolled_at=now()-interval '40 days'")
  eq((await value('select public.mugsy_retention_report_v1() as result')).cohorts.length,0,'internal test accounts do not enter retention claims')
  for(const signature of ['public.claim_mugsy_owner_preview_v1(uuid,text)','public.revalidate_mugsy_owner_preview_v1(uuid,uuid,bigint)','public.complete_mugsy_owner_preview_v1(uuid,uuid,bigint,text)']) {
    for(const role of ['anon','authenticated']) eq(await value('select has_function_privilege($1,$2,\'execute\') as result',[role,signature]),false)
    eq(await value('select has_function_privilege(\'service_role\',$1,\'execute\') as result',[signature]),true)
  }
  eq(await value("select has_table_privilege('authenticated','private.mugsy_owner_previews','select') as result"),false)
  eq(await value("select relrowsecurity as result from pg_class where oid='private.mugsy_owner_previews'::regclass"),true)
  for (const [signature, fragments] of [
    ['public.claim_mugsy_batch_v1(integer)', ['where not q.diagnostic and q.status in', 'q.id=o.id and not q.diagnostic', 'where not q.diagnostic and q.user_id=o.user_id']],
    ['public.enqueue_mugsy_opportunities_v1(timestamptz)', ['where not diagnostic and status=', 'where not o.diagnostic and o.id=l.opportunity_id', 'delete from private.mugsy_owner_previews']],
    ['private.mugsy_suppression_reason(uuid,text,timestamptz,uuid)', ['o.id=l.opportunity_id and not o.diagnostic', 'diagnostic.id=l.opportunity_id and diagnostic.diagnostic']],
    ['public.revalidate_mugsy_delivery_v1(uuid,uuid,bigint,text)', ['where not q.diagnostic and q.user_id=o.user_id']],
  ]) {
    const source=await value('select pg_get_functiondef($1::regprocedure) as result',[signature])
    for(const fragment of fragments) eq(source.includes(fragment),true,'critical rewrite applied to actual function: '+fragment)
  }
  // Fenced reflection metadata comes from the actual occurrence, independently
  // of its delivery TTL; a wrong lease never receives authorized metadata.
  const legacy=ids(504),legacyDevice=ids(604),legacyVisit=ids(904),legacyOccurrence=ids(804),legacyDelivery=ids(1004),legacyToken=ids(1104)
  await db.query('insert into public.users(id,username) values($1,\'legacy\')',[legacy])
  await db.query('insert into public.notification_preferences(user_id,push_enabled) values($1,true)',[legacy])
  await db.query(`insert into public.user_reflection_preferences(user_id,delivery_activated,reflection_reminders,on_this_sip_reminders,client_capability_version)
    values($1,true,true,true,1)`,[legacy])
  await db.query(`insert into public.user_devices(id,user_id,device_id,push_token,environment,last_seen_at) values($1,$2,$1,repeat('a',64),'sandbox',now())`,[legacyDevice,legacy])
  await db.query("insert into public.visits(id,user_id,upload_state,created_at) values($1,$2,'complete',now()-interval '1 day')",[legacyVisit,legacy])
  await db.query(`insert into private.reflection_reminder_occurrences(id,user_id,reminder_kind,scheduled_at,expires_at,created_at)
    values($1,$2,'weekly_reflection',now(),now()+interval '4 hours',now())`,[legacyOccurrence,legacy])
  await db.query(`insert into private.reflection_reminder_deliveries(id,occurrence_id,status,claim_token,lease_version,device_record_id)
    values($1,$2,'processing',$3,1,$4)`,[legacyDelivery,legacyOccurrence,legacyToken,legacyDevice])
  const reflection=()=>value('select public.revalidate_reflection_reminder_delivery_v1($1,$2,1) as result',[legacyDelivery,legacyToken])
  const legacyResult=await reflection()
  eq(legacyResult.eligible,true)
  eq(legacyResult.route_expires_at,'2027-02-28T16:00:00+00:00')
  eq((await value('select public.revalidate_reflection_reminder_delivery_v1($1,gen_random_uuid(),1) as result',[legacyDelivery])).route_expires_at,undefined)
  await db.query("update private.reflection_reminder_occurrences set reminder_kind='on_this_day',target_visit_id=$2 where id=$1",[legacyOccurrence,legacyVisit])
  eq((await reflection()).route_expires_at,'2027-02-28T16:00:00+00:00')
  // A token can rotate without changing its still-owned installation row.
  // Authorization and invalid-token cleanup bind the exact claimed token.
  for (const [n, rotation] of [[505,'before'],[506,'after'],[507,'unchanged']]) {
    if(process.argv.includes('--red-unregistered') && rotation!=='after') continue
    const u=ids(n),d=ids(n+100),g=ids(n+200),o=ids(n+300)
    await seed(u,d,g,o)
    const claimed=await claim(g); eq(claimed.eligible,true)
    if(rotation==='before') {
      await db.query("update public.user_devices set push_token=repeat('b',64) where id=$1",[d])
      eq((await revalidate(g,claimed.delivery)).eligible,false,'rotated token cancels before network dispatch')
      eq(await value('select dispatch_started_at as result from private.mugsy_opportunities where id=$1',[o]),null)
    } else {
      eq((await revalidate(g,claimed.delivery)).eligible,true)
      if(rotation==='after') await db.query("update public.user_devices set push_token=repeat('b',64) where id=$1",[d])
      eq(await complete(g,claimed.delivery,'unregistered'),true)
      eq(await value('select disabled_at is not null as result from public.user_devices where id=$1',[d]),rotation==='unchanged',
        'unregistered old token must preserve a newly rotated valid binding')
    }
    eq(await value("select claimed_token_sha256=encode(sha256(convert_to(repeat('a',64),'UTF8')),'hex') as result from private.mugsy_owner_previews where id=$1",[g]),true)
    eq(await value("select to_jsonb(g)::text like '%'||repeat('a',64)||'%' as result from private.mugsy_owner_previews g where id=$1",[g]),false,'grant stores no raw token or nonce')
  }
  // Ninety-day operational cleanup also removes expired nonce grants.
  await db.query(`update private.mugsy_owner_previews set requested_consent_at=now()-interval '100 days',
    os_permission_confirmed_at=now()-interval '100 days',created_at=now()-interval '100 days',expires_at=now()-interval '100 days'+interval '10 minutes' where id=$1`,[grant])
  await value('select public.enqueue_mugsy_opportunities_v1() as result')
  eq(await value('select count(*)::int as result from private.mugsy_owner_previews where id=$1',[grant]),0)
  eq(await value('select to_jsonb(c) as result from private.mugsy_delivery_control c'),controlBefore)
  console.log(`PASS: ${checks} one-shot owner preview contracts`)
} catch(error) { console.error(error.message, error.position, error.internalPosition, error.internalQuery, error.query); if(error.where) console.error(error.where); process.exitCode=1 }
finally { await db.close(); mock.timers.reset() }
