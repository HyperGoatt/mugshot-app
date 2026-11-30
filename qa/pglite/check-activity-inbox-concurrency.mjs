import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import pg from 'pg'
import { createActivityInboxFixture, inboxMigration } from './activity-inbox-fixture.mjs'

const host = process.env.ACTIVITY_INBOX_TEST_SOCKET
if (!host?.startsWith('/tmp/mugsy-groups-pg-socket-')) throw new Error('Explicit disposable inbox-test Unix socket required')
const config = { host, port: 55484, database: 'mugsy_activity_inbox_contracts', application_name: 'mugsy-disposable-inbox-contracts' }
const a = new pg.Client(config), b = new pg.Client(config), c = new pg.Client(config)
const owner = '10000000-0000-4000-8000-000000000401'
const second = '10000000-0000-4000-8000-000000000402'
const device = '20000000-0000-4000-8000-000000000401'
const secondDevice = '20000000-0000-4000-8000-000000000402'
let checks = 0
const eq = (actual, expected, message) => { assert.deepEqual(actual, expected, message); checks++ }
const value = async (client, sql, args = []) => (await client.query(sql, args)).rows[0]?.result
const asOwner = (client, actor = owner) => client.query("select set_config('test.actor',$1,false),set_config('test.role','authenticated',false),set_config('request.headers','',false)", [actor])
const mark = (client, key = null) => value(client, 'select public.mark_activity_inbox_read_v1($1) as result', [key])
const unread = client => value(client, 'select public.get_activity_inbox_unread_v1() as result')
const get = client => value(client, 'select public.get_notification_groups_v1() as result')
const set = (client, enabled, revision) => value(client, "select public.set_notification_group_v1('reminders',$1,$2,gen_random_uuid(),'UTC') as result", [enabled, revision])
const confirm = (client, permit, installation, enqueuedAt = null) => value(client, 'select public.record_activity_inbox_nearby_v1($1,$2,$3) as result', [permit, installation, enqueuedAt])
const waiting = async fn => {
  let done = false
  const result = fn().then(result => ({ result })).catch(error => ({ error })).finally(() => { done = true })
  await new Promise(resolve => setTimeout(resolve, 80))
  eq(done, false, 'competing account mutation waits for committed state')
  return { result }
}
try {
  await Promise.all([a.connect(), b.connect(), c.connect()])
  eq(await value(a, 'select current_database() as result'), config.database)
  eq((await a.query('show listen_addresses')).rows[0].listen_addresses, '', 'fixture cluster has no TCP listener')
  await a.query('drop schema if exists private cascade;drop schema if exists auth cascade;drop schema public cascade;create schema public;')
  const adapter = { query: (...args) => a.query(...args), exec: sql => a.query(sql.replaceAll(/create role (anon|authenticated|service_role);/g,
    (_, role) => `do $$begin if not exists(select 1 from pg_roles where rolname='${role}') then create role ${role};end if;end$$;`)) }
  await createActivityInboxFixture(adapter)
  await a.query(await fs.readFile(new URL('../../supabase/migrations/' + inboxMigration, import.meta.url), 'utf8'))
  await a.query('insert into public.users(id,username) values($1,\'owner\'),($2,\'second\')', [owner, second])
  for (const client of [a, b, c]) await asOwner(client)
  const social = await value(a, `insert into public.activity_events(recipient_id,actor_user_id,kind,title,body,deep_link)
    values($1,$2,'comment','Fixture','Fixture','mugshot://activity') returning id as result`, [owner, second])
  await a.query('begin')
  eq(await mark(a, 'activity:' + social), 0)
  const allAfterSingle = await waiting(() => mark(b))
  await a.query('commit')
  eq((await allAfterSingle.result).result, 0, 'read all after concurrent single read returns remaining count')
  eq(await unread(c), { unread_total: 0, social_unread_count: 0 })
  const reminder = await value(a, `insert into private.mugsy_opportunities
    (user_id,opportunity_key,kind,priority,scheduled_at,expires_at,preference_revision,status,
      template_id,deep_link,dispatch_started_at,completed_at)
    values($1,'race-reminder','return_memory',50,now(),now()+interval '1 hour',0,'accepted',
      'return_memory_1','mugshot://mugsy/log',now(),now()) returning id as result`, [owner])
  await a.query(`insert into private.mugsy_attention_ledger(opportunity_id,user_id,kind,charged_at,outcome)
    values($1,$2,'return_memory',now(),'accepted')`, [reminder, owner])
  await a.query('begin'); eq(await mark(a), 0)
  const singleAfterAll = await waiting(() => mark(b, 'mugsy:' + reminder))
  await a.query('commit'); eq((await singleAfterAll.result).result, 0)
  eq(await value(c, 'select count(*)::int as result from private.activity_inbox_reads where user_id=$1', [owner]), 1)
  eq(await value(c, 'select opened_at as result from private.mugsy_opportunities where id=$1', [reminder]), null)
  eq(await unread(c), { unread_total: 0, social_unread_count: 0 })
  await a.query('delete from private.mugsy_attention_ledger')
  let g = await get(a); g = await set(a, true, g.revision)
  await a.query('update private.mugsy_preferences set window_start_minute=0,window_end_minute=1440 where user_id=$1', [owner])
  await a.query(`insert into public.user_devices(id,user_id,device_id,push_token,environment,last_seen_at,mugsy_capability_version,mugsy_baseline_ready)
    values($1,$2,$1,'fixture','production',now(),1,true)`, [device, owner])
  await a.query("update private.mugsy_delivery_control set mode='pilot',shadow_started_at=now()-interval '8 days',pilot_user_ids=array[$1::uuid,$2::uuid]", [owner, second])
  const permit = await value(a, 'select public.request_mugsy_nearby_permit_v1($1,gen_random_uuid()) as result', [device])
  eq(permit.allowed, true)
  const originalEnqueue = await value(a, "select now()-interval '5 minutes 30 seconds' as result")
  await a.query(`update private.mugsy_opportunities set scheduled_at=now()-interval '6 minutes',
    expires_at=now()-interval '5 minutes',created_at=now()-interval '6 minutes' where id=$1`, [permit.permit_id])
  await a.query('begin'); g = await set(a, false, g.revision)
  const blockedAck = await waiting(() => confirm(b, permit.permit_id, device, originalEnqueue))
  await a.query('commit'); eq((await blockedAck.result).result, false, 'OFF committed first prevents the post-enqueue receipt')
  eq(await value(c, 'select count(*)::int as result from private.activity_inbox_nearby_receipts where permit_id=$1', [permit.permit_id]), 0)
  eq(await value(c, 'select count(*)::int as result from private.mugsy_attention_ledger where opportunity_id=$1', [permit.permit_id]), 1)
  // Reverse ordering: a genuinely recorded enqueue remains historical after
  // OFF. A concurrent duplicate acknowledgement cannot add another item.
  for (const client of [a, b, c]) await asOwner(client, second)
  let g2 = await get(a); g2 = await set(a, true, g2.revision)
  await a.query('update private.mugsy_preferences set window_start_minute=0,window_end_minute=1440 where user_id=$1', [second])
  await a.query(`insert into public.user_devices(id,user_id,device_id,push_token,environment,last_seen_at,mugsy_capability_version,mugsy_baseline_ready)
    values($1,$2,$1,'fixture','production',now(),1,true)`, [secondDevice, second])
  const permit2 = await value(a, 'select public.request_mugsy_nearby_permit_v1($1,gen_random_uuid()) as result', [secondDevice])
  eq(permit2.allowed, true)
  await a.query('begin'); eq(await confirm(a, permit2.permit_id, secondDevice), true)
  const duplicate = await waiting(() => confirm(b, permit2.permit_id, secondDevice))
  const pendingOff = await waiting(() => set(c, false, g2.revision))
  await a.query('commit')
  eq((await duplicate.result).result, true)
  eq((await pendingOff.result).result.reminders_enabled, false)
  eq(await value(a, 'select count(*)::int as result from private.activity_inbox_nearby_receipts where permit_id=$1', [permit2.permit_id]), 1)
  const key = 'nearby:' + permit2.permit_id
  eq((await a.query('select * from public.list_activity_inbox_v1()')).rows.some(r => r.inbox_key === key), true)
  eq(await mark(a, key), 0)
  eq(await unread(b), { unread_total: 0, social_unread_count: 0 })
  const history = await value(a, 'select public.get_activity_inbox_destination_v1($1) as result', [key])
  eq(history.recipient_id, second)
  await asOwner(c, owner)
  eq(await value(c, 'select public.get_activity_inbox_destination_v1($1) as result', [key]), null)
  console.log(`Activity inbox concurrency: ${checks} checks passed (three connections, concurrent reads, duplicate enqueue receipts, OFF ordering).`)
} catch (error) { console.error(error.message); if (error.where) console.error(error.where); process.exitCode = 1 }
finally { await Promise.allSettled([a.query('rollback'), b.query('rollback'), c.query('rollback')]); await Promise.allSettled([a.end(), b.end(), c.end()]) }
