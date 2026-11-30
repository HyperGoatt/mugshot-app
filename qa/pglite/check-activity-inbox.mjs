import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import { mock } from 'node:test'
import { PGlite } from '@electric-sql/pglite'
import { createActivityInboxFixture, inboxMigration } from './activity-inbox-fixture.mjs'

mock.timers.enable({ apis: ['Date'], now: Date.UTC(2026, 10, 30, 16) })
const db = new PGlite()
const owner = '10000000-0000-4000-8000-000000000301'
const other = '10000000-0000-4000-8000-000000000302'
const device = '20000000-0000-4000-8000-000000000301'
const otherDevice = '20000000-0000-4000-8000-000000000302'
const visit = '30000000-0000-4000-8000-000000000301'
let checks = 0
const eq = (actual, expected, message) => { assert.deepEqual(actual, expected, message); checks++ }
const value = async (sql, args = []) => (await db.query(sql, args)).rows[0]?.result
const user = async id => db.query("select set_config('test.actor',$1,false),set_config('test.role','authenticated',false),set_config('request.headers','',false)", [id])
const list = (limit = 50, cursor = null) => db.query('select * from public.list_activity_inbox_v1($1,$2,$3,$4)', [limit, cursor?.created_at ?? null, cursor?.event_id ?? null, cursor?.inbox_key ?? null]).then(r => r.rows)
const unread = () => value('select public.get_activity_inbox_unread_v1() as result')
const mark = key => value('select public.mark_activity_inbox_read_v1($1) as result', [key ?? null])
const destination = key => value('select public.get_activity_inbox_destination_v1($1) as result', [key])
const rejects = async (fn, code) => { await assert.rejects(fn, e => e.code === code); checks++ }
try {
  await createActivityInboxFixture(db)
  await db.query('insert into public.users(id,username) values($1,\'owner\'),($2,\'other\')', [owner, other])
  await db.query("insert into public.visits(id,user_id,upload_state,created_at) values($1,$2,'complete',now()-interval '2 days')", [visit, owner])
  await user(owner)
  const social = await value("insert into public.activity_events(recipient_id,actor_user_id,kind,title,body,deep_link,visit_id) values($1,$2,'comment','Old title','Old body','mugshot://visit/'||$3::text,$3::uuid) returning id as result", [owner, other, visit])
  if (process.argv.includes('--red')) {
    eq(await value('select public.mark_activity_read_v1($1) as result', [social]), 0,
      'native needs remaining unread after a read, but legacy RPC returns rows updated')
    throw new Error('Expected legacy count bug to reproduce')
  }
  await db.exec(await fs.readFile(new URL('../../supabase/migrations/' + inboxMigration, import.meta.url), 'utf8'))
  eq(await unread(), { unread_total: 1, social_unread_count: 1 })
  eq(await mark('activity:' + social), 0, 'new read contract returns remaining social unread')
  eq(await mark('activity:' + social), 0, 'read is idempotent')
  eq((await list())[0].inbox_key, 'activity:' + social)
  eq((await list())[0].title, '@other commented on your Mugshot', 'social copy stays authoritative')
  eq((await list())[0].actor_user_id, other)
  eq((await list())[0].reminder_metadata, null)
  const catalog = JSON.parse(await fs.readFile(new URL('../../supabase/functions/_shared/mugsy-copy-v1.json', import.meta.url), 'utf8'))
  eq((await db.query('select * from private.activity_inbox_template_copy order by id')).rows,
    catalog.templates.map(({ id, family, title, body }) => ({ id, family, title, body })).sort((a, b) => a.id.localeCompare(b.id)),
    'inbox copy is the reviewed canonical registry snapshot')
  const baselineMode = await value('select mode as result from private.mugsy_delivery_control where singleton')
  const opportunity = async (options = {}) => {
    const id = options.id ?? crypto.randomUUID()
    const kind = options.kind ?? 'return_memory'
    await db.query(`insert into private.mugsy_opportunities(id,user_id,opportunity_key,kind,priority,
      scheduled_at,expires_at,week_end,target_visit_id,preference_revision,status,template_id,
      deep_link,created_at,dispatch_started_at,completed_at)
      values($1,$2,$3,$4,50,'2026-11-29T23:00Z','2026-11-30T03:00Z',$5,$6,0,$7,$8,
      'mugshot://mugsy/log',$9,$10,$11)`, [id, options.owner ?? owner,
      options.key ?? 'fixture:' + id, kind, options.week ?? null, options.target ?? null,
      options.status ?? 'accepted', options.noTemplate ? null : (options.template ?? kind + '_1'),
      options.created ?? '2026-11-29T23:00Z', options.noDispatch ? null : '2026-11-29T23:00:01Z',
      options.completed ?? '2026-11-29T23:00:02Z'])
    if (!options.noLedger) await db.query(`insert into private.mugsy_attention_ledger
      (opportunity_id,user_id,kind,charged_at,shadow,outcome) values($1,$2,$3,'2026-11-29T23:00Z',$4,$5)`,
    [id, options.owner ?? owner, kind, options.shadow ?? false, options.outcome ?? 'accepted'])
    return id
  }
  const reflection = async (kind, target = null, status = 'sent', date = '2026-11-29', scheduled = '2026-11-29T23:00Z') => {
    const id = crypto.randomUUID()
    await db.query(`insert into private.reflection_reminder_occurrences
      (id,user_id,reminder_kind,target_visit_id,scheduled_at,expires_at,local_occurrence_date,timezone_name,created_at)
      values($1,$2,$3,$4,$5,$5::timestamptz+interval '4 hours',$6,'UTC',$5)`, [id, owner, kind, target, scheduled, date])
    // Real production sends have one receipt per device: these are one item.
    for (let i = 0; i < 2; i++) await db.query(`insert into private.reflection_reminder_deliveries
      (id,occurrence_id,status,completed_at) values(gen_random_uuid(),$1,$2,$3::timestamptz+interval '1 minute')`, [id, status, scheduled])
    return id
  }
  const endpoint = '2026-11-29T23:00:00.000000Z'
  const weeklyKey = 'weekly:' + endpoint
  const oldWeekly = await reflection('weekly_reflection')
  let rows = await list()
  eq(rows.filter(r => r.inbox_key === weeklyKey).length, 1, 'legacy per-device sends collapse into one occurrence')
  let weekly = rows.find(r => r.inbox_key === weeklyKey)
  eq(weekly.actor_user_id, null, 'Mugsy has no fabricated user identity')
  eq(weekly.kind, 'mugsy_reminder')
  eq(weekly.reminder_metadata.source, 'reflection')
  eq(weekly.reminder_metadata.occurrence_id, oldWeekly)
  eq(weekly.deep_link, 'mugshot://mugsy/weekly?end=' + endpoint)
  eq((await destination(weeklyKey)).week_end, '2026-11-29T23:00:00+00:00', 'late tap preserves the promised week after push TTL')
  eq((await destination(weeklyKey)).expires_at, '2027-02-27T23:00:00+00:00')
  eq(await unread(), { unread_total: 1, social_unread_count: 0 }, 'reminders do not inflate app-icon badge')
  await mark(weeklyKey)
  const weeklyRead = (await list()).find(r => r.inbox_key === weeklyKey).read_at
  const newWeekly = await opportunity({ kind: 'weekly_pour', week: endpoint })
  rows = await list()
  weekly = rows.find(r => r.inbox_key === weeklyKey)
  eq(rows.filter(r => r.inbox_key === weeklyKey).length, 1, 'Mugsy and reflection never duplicate a week')
  eq(weekly.reminder_metadata.source, 'mugsy')
  eq(weekly.reminder_metadata.occurrence_id, newWeekly)
  eq(weekly.read_at, weeklyRead, 'read survives preferred source changing across devices')
  eq(await value('select opened_at as result from private.mugsy_opportunities where id=$1', [newWeekly]), null)
  const anniversaryKey = 'anniversary:' + visit + ':2026-11-30'
  await reflection('on_this_day', visit, 'sent', '2026-11-30', '2026-11-30T10:00Z')
  await opportunity({ kind: 'on_this_day', key: 'anniversary:2026-11-30', target: visit })
  eq((await list()).filter(r => r.inbox_key === anniversaryKey).length, 1)
  eq((await destination(anniversaryKey)).deep_link, 'mugshot://mugsy/memory/' + visit)
  await db.query("select set_config('test.denied_visit',$1,false)", [visit])
  eq(await destination(anniversaryKey), null, 'destination rechecks memory visibility')
  eq((await list()).some(r => r.inbox_key === anniversaryKey), false)
  await db.exec("select set_config('test.denied_visit','',false)")
  for (const status of ['candidate', 'shadow', 'reserved', 'processing', 'unknown', 'failed', 'suppressed', 'cancelled']) {
    const id = await opportunity({ status })
    eq((await list()).some(r => r.event_id === id), false, status + ' is never represented as a sent notification')
  }
  for (const options of [{ shadow: true }, { noLedger: true }, { noDispatch: true }, { noTemplate: true },
    { outcome: 'unknown' }, { outcome: 'reserved' }, { template: 'return_memory_9' },
    { kind: 'social_digest', template: 'social_digest_1' }, { created: '2026-08-01T00:00Z' }]) {
    const id = await opportunity(options)
    eq((await list()).some(r => r.event_id === id), false, JSON.stringify(options) + ' is not genuine reviewed send history')
  }
  for (const status of ['pending', 'processing', 'failed', 'cancelled']) {
    const id = await reflection('on_this_day', visit, status)
    eq((await list()).some(r => r.event_id === id), false, 'legacy ' + status + ' stays out of history')
  }
  const foreign = await opportunity({ owner: other })
  eq((await list()).some(r => r.event_id === foreign), false)
  eq(await destination('mugsy:' + foreign), null)
  eq(await mark('mugsy:' + foreign), 0)
  eq(await value('select count(*)::int as result from private.activity_inbox_reads where inbox_key=$1', ['mugsy:' + foreign]), 0)
  await db.query("select set_config('request.headers',$1,false)", [JSON.stringify({ 'x-mugshot-account-id': other })])
  for (const fn of [() => list(), unread, () => mark(null), () => destination(weeklyKey)]) await rejects(fn, '42501')
  await user(owner)
  await db.exec("select set_config('test.actor','',false)")
  for (const fn of [() => list(), unread, () => mark(null), () => destination(weeklyKey)]) await rejects(fn, '28000')
  await user(owner)
  const freshSocial = await value(`insert into public.activity_events(recipient_id,actor_user_id,kind,title,body,deep_link)
    values($1,$2,'friend_request','Old','Old','mugshot://activity') returning id as result`, [owner, other])
  eq(await mark(anniversaryKey), 1, 'reading a reminder leaves real social unread intact')
  eq(await mark('activity:' + freshSocial), 0)
  eq(await mark(null), 0, 'Read All returns remaining count and includes reminder-only unread')
  eq(await unread(), { unread_total: 0, social_unread_count: 0 })
  eq(await value('select opened_at as result from private.mugsy_opportunities where id=$1', [newWeekly]), null, 'Read All is not route-open analytics')
  // Forced UUID/timestamp collision exercises the fourth cursor across source
  // namespaces. Pagination never drops the social row sharing the reminder ID.
  const tie = crypto.randomUUID()
  await opportunity({ id: tie, completed: '2026-11-30T15:00Z' })
  await db.query(`insert into public.activity_events(id,recipient_id,actor_user_id,kind,title,body,deep_link,created_at)
    values($1,$2,$3,'comment','Old','Old','mugshot://activity','2026-11-30T15:00Z')`, [tie, owner, other])
  let cursor = null; const pagedKeys = []
  for (let i = 0; i < 20; i++) {
    const page = await list(1, cursor)
    if (!page.length) break
    pagedKeys.push(page[0].inbox_key); cursor = page[0]
  }
  const allKeys = (await list()).map(r => r.inbox_key)
  eq(pagedKeys, allKeys, 'cursor preserves same timestamp and UUID across source keys')
  eq(new Set(pagedKeys).size, pagedKeys.length)
  eq(pagedKeys.includes('activity:' + tie) && pagedKeys.includes('mugsy:' + tie), true)
  // The account-specific read state is shared with legacy devices, while OFF
  // controls only future interruptions and never erases genuine history.
  const group = await value('select public.get_notification_groups_v1() as result')
  eq(group.reminders_enabled, false)
  eq((await list()).some(r => r.inbox_key === weeklyKey), true)
  const beforeSuppression = (await unread()).social_unread_count
  await db.query('update public.activity_events set suppressed_at=now() where id=$1', [tie])
  eq((await list()).some(r => r.inbox_key === 'activity:' + tie), false)
  eq((await unread()).social_unread_count, beforeSuppression - 1)
  await db.query('update public.visits set upload_state=\'failed\' where id=$1', [visit])
  eq(await destination(anniversaryKey), null)
  eq(await destination(weeklyKey), null, 'empty/deleted promised week has no authorized reminder destination')
  await db.query('update public.visits set upload_state=\'complete\' where id=$1', [visit])
  // Fresh Nearby permits use the real attention policy, not a fixture replica.
  await user(other)
  await db.query('delete from private.mugsy_attention_ledger where user_id=$1', [other])
  let otherGroups = await value('select public.get_notification_groups_v1() as result')
  otherGroups = await value('select public.set_notification_group_v1(\'reminders\',true,$1,gen_random_uuid(),\'UTC\') as result', [otherGroups.revision])
  await db.query(`insert into public.user_devices(id,user_id,device_id,push_token,environment,last_seen_at,mugsy_capability_version,mugsy_baseline_ready)
    values($1,$2,$1,'fixture','production',now(),1,true),($3,$4,$3,'fixture','production',now(),1,true)`, [otherDevice, other, device, owner])
  await db.exec("update private.mugsy_delivery_control set mode='pilot',shadow_started_at=now()-interval '8 days'")
  await db.query('update private.mugsy_delivery_control set pilot_user_ids=array[$1::uuid]', [other])
  const permit = await value('select public.request_mugsy_nearby_permit_v1($1,gen_random_uuid()) as result', [otherDevice])
  eq(permit.allowed, true)
  const nearbyKey = 'nearby:' + permit.permit_id
  eq((await list()).some(r => r.inbox_key === nearbyKey), false, 'grant alone is not a local enqueue receipt')
  const nearby = (permitID, installationID, enqueuedAt = null) => process.argv.includes('--red-nearby') ? value('select public.record_activity_inbox_nearby_v1($1,$2) as result', [permitID, installationID]) : value('select public.record_activity_inbox_nearby_v1($1,$2,$3) as result', [permitID, installationID, enqueuedAt])
  eq(await nearby(permit.permit_id, device), false, 'wrong installation cannot confirm')
  await user(owner); eq(await nearby(permit.permit_id, otherDevice), false, 'wrong account cannot confirm')
  await user(other)
  await db.exec("update private.mugsy_delivery_control set mode='shadow'")
  eq(await nearby(permit.permit_id, otherDevice), false, 'shadow diagnostics cannot become history')
  await db.exec("update private.mugsy_delivery_control set mode='pilot'")
  await db.query('update private.mugsy_preferences set paused_indefinitely=true where user_id=$1', [other])
  eq(await nearby(permit.permit_id, otherDevice), false, 'pause wins before acknowledgement')
  await db.query('update private.mugsy_preferences set paused_indefinitely=false,revision=revision+1 where user_id=$1', [other])
  eq(await nearby(permit.permit_id, otherDevice), false, 'stale preference revision cannot acknowledge')
  await db.query('update private.mugsy_opportunities set preference_revision=(select revision from private.mugsy_preferences where user_id=$1) where id=$2', [other, permit.permit_id])
  if (!process.argv.includes('--red-nearby')) eq(await nearby(permit.permit_id, otherDevice, '2026-11-30T16:00:31Z'), false, 'future enqueue timestamps over 30 seconds are rejected')
  if (!process.argv.includes('--red-nearby')) eq(await nearby(permit.permit_id, otherDevice, '2026-11-30T15:59:59Z'), false, 'enqueue timestamp cannot predate its original permit')
  if (!process.argv.includes('--red-nearby')) eq(await nearby(permit.permit_id, otherDevice, '2026-11-30T16:01:01Z'), false, 'enqueue timestamp cannot outlive its original permit')
  await db.query(`update private.mugsy_opportunities set scheduled_at=now()-interval '6 minutes',
    expires_at=now()-interval '5 minutes',created_at=now()-interval '6 minutes' where id=$1`, [permit.permit_id])
  if (process.argv.includes('--red-nearby')) {
    eq(await value('select public.record_activity_inbox_nearby_v1($1,$2) as result', [permit.permit_id, otherDevice]), true,
      'a real OS enqueue acknowledgement must survive a network retry beyond its 60-second permit')
  }
  eq(await nearby(permit.permit_id, otherDevice), false, 'NULL compatibility fallback only acknowledges fresh grants')
  await db.query("update private.mugsy_opportunities set created_at=now()-interval '91 days' where id=$1", [permit.permit_id])
  eq(await nearby(permit.permit_id, otherDevice, '2026-11-30T15:54:30Z'), false, 'receipts cannot outlive the original occurrence retention')
  await db.query("update private.mugsy_opportunities set created_at=now()-interval '6 minutes' where id=$1", [permit.permit_id])
  for (const stamp of ['infinity', '-infinity', '2026-11-30T15:55:00Z']) {
    eq(await nearby(permit.permit_id, otherDevice, stamp), false, 'only finite timestamps strictly inside the grant window are accepted')
  }
  await db.exec("update private.mugsy_delivery_control set disabled_kinds=array['nearby']")
  eq(await nearby(permit.permit_id, otherDevice, '2026-11-30T15:54:30Z'), false, 'current category kill switch still gates a delayed acknowledgement')
  await db.exec("update private.mugsy_delivery_control set disabled_kinds='{}',circuit_until=now()+interval '1 hour'")
  eq(await nearby(permit.permit_id, otherDevice, '2026-11-30T15:54:30Z'), false, 'current provider circuit gate is retained')
  await db.exec('update private.mugsy_delivery_control set circuit_until=null')
  // Returning online, quiet hours, subsequent activity and later budget use
  // cannot retroactively invalidate an already completed OS enqueue.
  await db.query(`update private.mugsy_attention_state set active_until=now()+interval '1 hour' where user_id=$1`, [other])
  await db.query('update private.mugsy_preferences set window_end_minute=900 where user_id=$1', [other])
  eq(await nearby(permit.permit_id, otherDevice, '2026-11-30T15:54:30Z'), true, 'durable receipt uses the original valid enqueue time')
  eq(await nearby(permit.permit_id, otherDevice), true, 'post-enqueue receipt retry is idempotent')
  let nearbyRow = (await list()).find(r => r.inbox_key === nearbyKey)
  eq(nearbyRow.created_at.toISOString(), '2026-11-30T15:54:30.000Z', 'history keeps original enqueue time rather than online retry time')
  eq(nearbyRow.reminder_metadata.source, 'nearby')
  eq(nearbyRow.reminder_metadata.memory_id, null)
  eq(Object.keys(nearbyRow.reminder_metadata).some(k => /cafe|latitude|longitude|coordinate/.test(k)), false)
  eq(await value('select count(*)::int as result from private.activity_inbox_nearby_receipts where permit_id=$1', [permit.permit_id]), 1)
  eq(await value('select count(*)::int as result from private.mugsy_attention_ledger where opportunity_id=$1', [permit.permit_id]), 1, 'ack never charges twice or releases the original charge')
  await mark(nearbyKey)
  eq((await list()).find(r => r.inbox_key === nearbyKey).read_at !== null, true)
  otherGroups = await value('select public.set_notification_group_v1(\'reminders\',false,$1,gen_random_uuid(),\'UTC\') as result', [otherGroups.revision])
  eq(await nearby(permit.permit_id, otherDevice, '2026-11-30T15:54:30Z'), true, 'confirmed receipt remains idempotent after consent withdrawal')
  eq((await list()).some(r => r.inbox_key === nearbyKey), true, 'disabling reminders preserves confirmed enqueue history')
  await db.query('delete from public.user_devices where id=$1', [otherDevice])
  eq((await list()).some(r => r.inbox_key === nearbyKey), true, 'device cleanup preserves confirmed history')
  const exported = await value('select public.get_mugsy_owner_data_v1() as result')
  eq(exported.nearby_enqueued_receipts.length, 1)
  eq(exported.activity_inbox_reads.some(r => r.inbox_key === nearbyKey), true)
  await user(owner)
  eq((await value('select public.get_mugsy_owner_data_v1() as result')).nearby_enqueued_receipts.length, 0)
  for (const signature of ['public.list_activity_inbox_v1(integer,timestamptz,uuid,text)',
    'public.get_activity_inbox_unread_v1()', 'public.mark_activity_inbox_read_v1(text)',
    'public.get_activity_inbox_destination_v1(text)', 'public.record_activity_inbox_nearby_v1(uuid,uuid,timestamptz)']) {
    eq(await value('select has_function_privilege(\'anon\',$1,\'execute\') as result', [signature]), false)
    eq(await value('select has_function_privilege(\'authenticated\',$1,\'execute\') as result', [signature]), true)
  }
  for (const table of ['activity_inbox_reads', 'activity_inbox_nearby_receipts', 'activity_inbox_template_copy']) {
    eq(await value(`select has_table_privilege('authenticated','private.${table}','select') as result`), false)
    eq(await value('select relrowsecurity as result from pg_class where oid=$1::regclass', ['private.' + table]), true)
  }
  eq(await value("select has_function_privilege('authenticated','private.activity_inbox_reminders_v1(uuid)','execute') as result"), false)
  // The new history functions never activate production sending.
  eq(baselineMode, 'off')
  await db.exec("update private.mugsy_delivery_control set mode='shadow'")
  const shadowBefore = await value('select to_jsonb(c) as result from private.mugsy_delivery_control c')
  await list(); await unread(); await mark(null); await destination(weeklyKey)
  eq(await value('select to_jsonb(c) as result from private.mugsy_delivery_control c'), shadowBefore)
  await db.exec('set role authenticated')
  eq((await unread()).social_unread_count, 0, 'owner RPC operates without client access to private tables')
  await rejects(() => db.query('select * from private.activity_inbox_reads'), '42501')
  await db.exec('reset role')
  await user(other)
  await db.query('delete from public.users where id=$1', [other])
  eq(await value('select count(*)::int as result from private.activity_inbox_nearby_receipts where user_id=$1', [other]), 0)
  eq(await value('select count(*)::int as result from private.activity_inbox_reads where user_id=$1', [other]), 0)
  console.log(`PASS: ${checks} Activity inbox contracts`)
} catch (error) {
  console.error(error)
  process.exitCode = 1
} finally { await db.close(); mock.timers.reset() }
