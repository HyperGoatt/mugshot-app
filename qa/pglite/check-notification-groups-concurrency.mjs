import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import pg from 'pg'
import { createNotificationGroupsFixture, groupMigration } from './notification-groups-fixture.mjs'
const host = process.env.NOTIFICATION_GROUP_TEST_SOCKET
if (!host?.startsWith('/tmp/mugsy-groups-pg-socket-')) throw new Error('Explicit disposable local group-test Unix socket required')
const config = { host, port: 55484, database: 'mugsy_groups_contracts', application_name: 'mugsy-disposable-group-contracts' }
const a = new pg.Client(config), b = new pg.Client(config), c = new pg.Client(config)
const owner = '10000000-0000-4000-8000-000000000301', device = '20000000-0000-4000-8000-000000000301'
let checks = 0
const eq = (actual, expected, message) => { assert.deepEqual(actual, expected, message); checks++ }
const value = async (client, sql, args = []) => (await client.query(sql, args)).rows[0]?.result
const get = client => value(client, 'select public.get_notification_groups_v1() as result')
const set = (client, group, enabled, revision) => value(client, "select public.set_notification_group_v1($1,$2,$3,gen_random_uuid(),'UTC') as result", [group, enabled, revision])
const asOwner = client => client.query("select set_config('test.actor',$1,false),set_config('test.role','authenticated',false),set_config('request.headers','',false)", [owner])
try {
  await Promise.all([a.connect(), b.connect(), c.connect()])
  eq(await value(a, 'select current_database() as result'), 'mugsy_groups_contracts')
  eq((await a.query('show listen_addresses')).rows[0].listen_addresses, '', 'cluster does not listen on TCP')
  await a.query('drop schema if exists private cascade;drop schema if exists auth cascade;drop schema public cascade;create schema public;')
  const adapter = { query: (...args) => a.query(...args), exec: sql => a.query(sql.replaceAll(/create role (anon|authenticated|service_role);/g, (_, role) => `do $$begin if not exists(select 1 from pg_roles where rolname='${role}') then create role ${role};end if;end$$;`)) }
  await createNotificationGroupsFixture(adapter)
  await a.query('insert into public.users(id) values($1)', [owner])
  await a.query('insert into public.notification_preferences(user_id,push_enabled) values($1,true)', [owner])
  await a.query(await fs.readFile(new URL('../../supabase/migrations/' + groupMigration, import.meta.url), 'utf8'))
  // Both actual startup orderings, with the first transaction still open.
  // Merely reading registration preferences is never Friend activity consent.
  const oldReadOwner = '10000000-0000-4000-8000-000000000311'
  const groupReadOwner = '10000000-0000-4000-8000-000000000312'
  for (const [freshOwner, legacyFirst] of [[oldReadOwner, true], [groupReadOwner, false]]) {
    await a.query('insert into public.users(id) values($1)', [freshOwner])
    for (const client of [a, b]) await client.query("select set_config('test.actor',$1,false),set_config('test.role','authenticated',false),set_config('request.headers','',false)", [freshOwner])
    await a.query('begin')
    if (legacyFirst) eq(await value(a, 'select (public.get_notification_preferences_v1()).push_enabled as result'), false)
    else eq((await get(a)).friend_activity_enabled, false)
    let startupFinished = false
    const waitingStartup = (legacyFirst ? get(b) : value(b, 'select (public.get_notification_preferences_v1()).push_enabled as result'))
      .finally(() => { startupFinished = true })
    await new Promise(resolve => setTimeout(resolve, 80))
    eq(startupFinished, false, 'second startup path waits without inventing consent')
    await a.query('commit')
    const startupResult = await waitingStartup
    eq(legacyFirst ? startupResult.friend_activity_enabled : startupResult, false)
    const startupGroups = await get(a)
    eq(startupGroups.any_push_enabled, false)
    await a.query('delete from public.users where id=$1', [freshOwner])
  }
  for (const client of [a, b, c]) await asOwner(client)
  const initial = await get(a)
  eq(initial.reminders_enabled, false); eq(initial.friend_activity_enabled, true)
  await a.query('begin')
  const first = await set(a, 'friend_activity', false, initial.revision)
  let secondFinished = false
  const second = set(b, 'reminders', true, initial.revision).then(result => ({ result })).catch(error => ({ error })).finally(() => { secondFinished = true })
  await new Promise(resolve => setTimeout(resolve, 80))
  eq(secondFinished, false, 'concurrent sibling change waits on account lock')
  await a.query('commit')
  eq((await second).error?.code, '40001', 'stale sibling snapshot cannot overwrite current consent')
  let current = await get(b)
  eq(current.reminders_enabled, false); eq(current.friend_activity_enabled, false)
  current = await set(b, 'reminders', true, current.revision)
  eq(current.reminders_enabled, true); eq(current.friend_activity_enabled, false); eq(current.any_push_enabled, true)
  await a.query("update private.mugsy_preferences set window_start_minute=0,window_end_minute=1440 where user_id=$1", [owner])
  await a.query("insert into public.user_devices(id,user_id,device_id,push_token,environment,last_seen_at,mugsy_capability_version,mugsy_baseline_ready) values($1,$2,$1,'fixture','production',now(),1,true)", [device, owner])
  await c.query("select set_config('test.actor','',false),set_config('test.role','service_role',false)")
  await c.query("update private.mugsy_delivery_control set shadow_started_at=now()-interval '8 days'")
  await value(c, "select public.configure_mugsy_delivery_v1('pilot',array[$1::uuid]) as result", [owner])
  await asOwner(c)
  const nonce = crypto.randomUUID()
  const permit = await value(c, 'select public.request_mugsy_nearby_permit_v1($1,$2) as result', [device, nonce])
  eq(permit.allowed, true)
  await a.query('begin'); await set(a, 'reminders', false, current.revision)
  let replayFinished = false
  const replay = value(c, 'select public.request_mugsy_nearby_permit_v1($1,$2) as result', [device, nonce]).finally(() => { replayFinished = true })
  await new Promise(resolve => setTimeout(resolve, 80)); eq(replayFinished, false)
  await a.query('commit'); eq((await replay).allowed, false, 'Reminder OFF defeats cached permit after commit')
  eq(await value(a, 'select count(*)::int as result from private.mugsy_attention_ledger where opportunity_id=$1', [permit.permit_id]), 1)
  current = await get(b); current = await set(b, 'friend_activity', true, current.revision); current = await set(b, 'reminders', true, current.revision)
  await a.query('delete from private.mugsy_attention_ledger')
  const nextNonce = crypto.randomUUID()
  const retainedPermit = await value(c, 'select public.request_mugsy_nearby_permit_v1($1,$2) as result', [device, nextNonce])
  eq(retainedPermit.allowed, true)
  const mugsyRevision = await value(a, 'select revision as result from private.mugsy_preferences where user_id=$1', [owner])
  await a.query('begin'); await set(a, 'friend_activity', false, current.revision)
  const unchangedReplay = value(c, 'select public.request_mugsy_nearby_permit_v1($1,$2) as result', [device, nextNonce])
  await a.query('commit'); eq((await unchangedReplay).allowed, true, 'Friend OFF preserves already-authorized Reminder permit')
  eq(await value(a, 'select revision as result from private.mugsy_preferences where user_id=$1', [owner]), mugsyRevision)
  current = await get(b); current = await set(b, 'friend_activity', true, current.revision)
  await value(a, "select public.set_mugsy_preferences_v1(false,'standard',660,0,1440,'UTC',null,false,$1,gen_random_uuid()) as result", [mugsyRevision])
  eq((await get(b)).reminders_enabled, true, 'Weekly remains enabled when legacy Mugsy is disabled')
  current = await get(b)
  await a.query('begin')
  await value(a, "select public.set_reflection_preferences_v2(false,true,false,false,'UTC',false,1) as result")
  const legacyCollision = set(b, 'friend_activity', false, current.revision).then(result => ({ result })).catch(error => ({ error }))
  await a.query('commit')
  eq((await legacyCollision).error?.code, '40001', 'last legacy family OFF advances facade CAS under concurrency')
  eq((await get(c)).reminders_enabled, false); eq((await get(c)).friend_activity_enabled, true)
  await a.query('delete from public.users where id=$1', [owner])
  eq(await value(a, 'select count(*)::int as result from private.notification_group_preferences'), 0)
  eq(await value(a, 'select count(*)::int as result from private.notification_group_requests'), 0)
  console.log(`Notification group concurrency: ${checks} checks passed (three connections, targeted CAS, legacy OFF and permit isolation).`)
} catch (error) { console.error(error.message); if (error.where) console.error(error.where); process.exitCode = 1 }
finally { await Promise.allSettled([a.end(), b.end(), c.end()]) }
