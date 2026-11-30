import assert from 'node:assert/strict'
import fs from 'node:fs/promises'
import { PGlite } from '@electric-sql/pglite'

// Resolver-focused fixture: helper semantics below model visibility/admission.
// Full screening, moderation and catalog-helper contracts live in the backend suite.
const db = new PGlite()
const beforeFix = process.argv.includes('--before-fix')
const owner = '10000000-0000-4000-8000-000000000001'
const friend = '10000000-0000-4000-8000-000000000002'
const stranger = '10000000-0000-4000-8000-000000000003'
const blocked = '10000000-0000-4000-8000-000000000004'
const cafe = '20000000-0000-4000-8000-000000000001'
const privateHeavyCafe = '20000000-0000-4000-8000-000000000002'
const unverifiedCafe = '20000000-0000-4000-8000-000000000003'
const signature = 'public.resolve_cafe_summary(text,double precision,double precision,text)'
let checks = 0
const eq = (actual, expected, message) => { assert.deepEqual(actual, expected, message); checks++ }
const actor = async (id, role = 'authenticated') => {
  await db.exec('reset role')
  await db.query("select set_config('request.jwt.claim.sub',$1,false)", [id ?? ''])
  await db.exec(`set role ${role}`)
}
const resolve = async (name = 'Shared Summary Cafe', place = 'fixture-visible') =>
  (await db.query('select * from public.resolve_cafe_summary($1,null,null,$2)', [name, place])).rows
const security = async () => (await db.query(`
  select p.prosecdef, p.proconfig, p.proowner::regrole::text as owner, p.proacl::text as acl,
    has_function_privilege('authenticated',p.oid,'EXECUTE') as caller,
    has_function_privilege('anon',p.oid,'EXECUTE') as anonymous,
    has_function_privilege('service_role',p.oid,'EXECUTE') as worker,
    has_schema_privilege('authenticated','private','USAGE') as private_usage,
    has_function_privilege('authenticated','private.can_read_cafe_catalog_as(uuid,uuid)','EXECUTE') as private_execute,
    has_function_privilege('authenticated','private.can_view_visit_as(uuid,uuid)','EXECUTE') as visit_helper_execute
  from pg_proc p where p.oid=$1::regprocedure`, [signature])).rows[0]
const fingerprints = async () => (await db.query(`
  select 'cafes' as relation,md5(string_agg(to_jsonb(t)::text,'' order by id)) as hash from public.cafes t
  union all select 'visits',md5(string_agg(to_jsonb(t)::text,'' order by id)) from public.visits t
  union all select 'states',md5(string_agg(to_jsonb(t)::text,'' order by user_id,cafe_id)) from public.user_cafe_states t
  union all select 'admission',md5(string_agg(to_jsonb(t)::text,'' order by cafe_id)) from private.cafe_catalog_admission t
  order by relation`)).rows

try {
  await db.exec(`
    create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth; create schema private;
    grant usage on schema auth,public to anon,authenticated,service_role;
    revoke all on schema private from public,anon,authenticated,service_role;
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
    $$;
    create table public.cafes(id uuid primary key,name text,address text,city text,
      latitude double precision,longitude double precision,identity_key text,apple_place_id text,website_url text);
    create table public.visits(id uuid primary key default gen_random_uuid(),cafe_id uuid,user_id uuid,
      visibility text,upload_state text,overall_score double precision,poster_photo_url text,created_at timestamptz);
    create table public.user_cafe_states(user_id uuid,cafe_id uuid,is_favorite boolean,want_to_try boolean);
    create table public.friends(user_id uuid,friend_user_id uuid);
    create table public.user_blocks(blocker_id uuid,blocked_id uuid);
    create table private.cafe_catalog_admission(cafe_id uuid primary key,submitted_by uuid,verified_at timestamptz);
    create function private.can_view_visit_as(p_visit uuid,p_viewer uuid) returns boolean
    language sql stable security definer set search_path='' as $$
      select p_viewer is not null and exists(select 1 from public.visits v where v.id=p_visit
        and v.upload_state='complete' and not exists(select 1 from public.user_blocks b
          where (b.blocker_id=p_viewer and b.blocked_id=v.user_id)
             or (b.blocked_id=p_viewer and b.blocker_id=v.user_id))
        and (v.user_id=p_viewer or v.visibility='everyone' or (v.visibility='friends'
          and exists(select 1 from public.friends f where f.user_id=p_viewer and f.friend_user_id=v.user_id)
          and exists(select 1 from public.friends f where f.user_id=v.user_id and f.friend_user_id=p_viewer))))
    $$;
    create function private.can_read_cafe_catalog_as(p_cafe uuid,p_viewer uuid) returns boolean
    language sql stable security definer set search_path='' as $$
      select exists(select 1 from private.cafe_catalog_admission a where a.cafe_id=p_cafe
        and (a.verified_at is not null or a.submitted_by=p_viewer))
    $$;
    revoke all on function private.can_view_visit_as(uuid,uuid),private.can_read_cafe_catalog_as(uuid,uuid)
      from public,anon,authenticated,service_role;
    create function public.can_view_visit(p_visit uuid) returns boolean
    language sql stable security definer set search_path='' as $$
      select private.can_view_visit_as(p_visit,auth.uid())
    $$;
    create function public.can_read_cafe_catalog_v1(p_cafe uuid) returns boolean
    language sql stable security definer set search_path='' as $$
      select private.can_read_cafe_catalog_as(p_cafe,auth.uid())
    $$;
    alter table public.cafes enable row level security;
    alter table public.visits enable row level security;
    alter table public.user_cafe_states enable row level security;
    grant select on public.cafes,public.visits,public.user_cafe_states to authenticated;
    create policy cafe_read on public.cafes for select to authenticated using(public.can_read_cafe_catalog_v1(id));
    create policy visit_read on public.visits for select to authenticated using(public.can_view_visit(id));
    create policy state_read on public.user_cafe_states for select to authenticated using(user_id=auth.uid());
    insert into public.cafes values
      ('${cafe}','Shared Summary Cafe','1 Fixture St','Example',1,2,'visible','fixture-visible',null),
      ('${privateHeavyCafe}','Shared Summary Cafe','2 Fixture St','Example',1,2,'private-heavy','fixture-private',null),
      ('${unverifiedCafe}','Unverified Fixture Cafe','3 Fixture St','Example',1,2,'unverified',null,null);
    insert into private.cafe_catalog_admission values
      ('${cafe}','${owner}',now()),('${privateHeavyCafe}','${owner}',now()),('${unverifiedCafe}','${owner}',null);
    insert into public.friends values('${owner}','${friend}'),('${friend}','${owner}');
    insert into public.user_blocks values('${blocked}','${owner}');
    insert into public.visits(cafe_id,user_id,visibility,upload_state,overall_score,poster_photo_url,created_at) values
      ('${cafe}','${owner}','everyone','complete',2,'https://fixture.invalid/public.jpg',now()-interval '3 days'),
      ('${cafe}','${owner}','friends','complete',4,'https://fixture.invalid/friends.jpg',now()-interval '2 days'),
      ('${cafe}','${owner}','private','complete',5,'https://fixture.invalid/private.jpg',now()-interval '1 day'),
      ('${cafe}','${owner}','everyone','processing',5,'https://fixture.invalid/pending.jpg',now());
    insert into public.visits(cafe_id,user_id,visibility,upload_state,overall_score,poster_photo_url,created_at)
      select '${privateHeavyCafe}','${owner}','private','complete',5,'https://fixture.invalid/hidden.jpg',now()
      from generate_series(1,10);
    insert into public.user_cafe_states values('${owner}','${cafe}',true,false),('${friend}','${cafe}',false,true);
  `)
  const journal = await fs.readFile(new URL('../../supabase/migrations/20260713035201_phase_two_journal_data.sql', import.meta.url), 'utf8')
  const canonical = journal.match(/create or replace function public\.resolve_cafe_summary[\s\S]*?\$\$;/i)?.[0]
  assert(canonical, 'owning resolver source must exist')
  const productionShape = canonical
    .replace('\nsecurity definer\n', '\n')
    .replace('where i.viewer is not null', 'where i.viewer is not null and private.can_read_cafe_catalog_as(c.id,i.viewer)')
    .replace(/\n\s+and private\.can_view_visit_as\([^\n]+/g, '')
  await db.exec(productionShape)
  await db.exec(`revoke all on function ${signature} from public,anon; grant execute on function ${signature} to authenticated,service_role;`)
  const beforeSecurity = await security()
  const beforeData = await fingerprints()
  eq(beforeSecurity.prosecdef, false)
  eq(beforeSecurity.private_usage, false)
  eq(beforeSecurity.private_execute, false)
  eq(beforeSecurity.visit_helper_execute, false)
  eq([beforeSecurity.caller, beforeSecurity.anonymous, beforeSecurity.worker], [true, false, true])
  eq(beforeSecurity.proconfig, ['search_path=""'])
  const migrationURL = new URL('../../supabase/migrations/20261130220038_restore_cafe_summary_authority.sql', import.meta.url)
  if (!beforeFix) {
    await db.exec(await fs.readFile(migrationURL, 'utf8'))
  }
  await actor(owner)
  let rows = await resolve()
  eq(rows.length, 1, 'authenticated resolver must execute without private-schema privileges')
  eq(rows[0].cafe_id, cafe)
  eq(Number(rows[0].visible_visit_count), 3)
  eq(rows[0].average_rating, 11 / 3)
  eq(rows[0].recent_cover, 'https://fixture.invalid/private.jpg')
  eq([rows[0].is_favorite, rows[0].want_to_try, rows[0].is_visited], [true, false, true])
  await actor(friend)
  rows = await resolve()
  eq(Number(rows[0].visible_visit_count), 2)
  eq(rows[0].average_rating, 3)
  eq(rows[0].recent_cover, 'https://fixture.invalid/friends.jpg')
  eq([rows[0].is_favorite, rows[0].want_to_try, rows[0].is_visited], [false, true, false])
  await actor(stranger)
  rows = await resolve()
  eq(Number(rows[0].visible_visit_count), 1)
  eq(rows[0].average_rating, 2)
  eq(rows[0].recent_cover, 'https://fixture.invalid/public.jpg')
  eq([rows[0].is_favorite, rows[0].want_to_try, rows[0].is_visited], [false, false, false])
  eq((await resolve('Shared Summary Cafe', null))[0].cafe_id, cafe, 'private visit counts must not influence candidate ranking')
  eq((await resolve('Unverified Fixture Cafe', null)).length, 0, 'another owner cannot discover an unverified cafe')
  await actor(owner)
  eq((await resolve('Unverified Fixture Cafe', null))[0].cafe_id, unverifiedCafe)
  await actor(blocked)
  rows = await resolve()
  eq(Number(rows[0].visible_visit_count), 0)
  eq(rows[0].average_rating, null)
  eq(rows[0].recent_cover, null)
  await actor(null)
  eq((await resolve()).length, 0)
  await actor(null, 'anon')
  await assert.rejects(resolve(), error => error.code === '42501'); checks++
  await actor(owner)
  await assert.rejects(db.query('select private.can_read_cafe_catalog_as($1,$2)', [cafe, owner]), error => error.code === '42501'); checks++
  await assert.rejects(db.query('select private.can_view_visit_as($1,$2)', [cafe, owner]), error => error.code === '42501'); checks++
  await db.exec('reset role')
  const afterSecurity = await security()
  eq(afterSecurity.prosecdef, true)
  eq({ ...afterSecurity, prosecdef: false }, beforeSecurity, 'repair must preserve owner, ACL, empty search path and helper denial')
  eq(await fingerprints(), beforeData, 'repair and reads must leave all fixture rows unchanged')
  const expectedBody = canonical
    .replace('where i.viewer is not null', 'where i.viewer is not null and private.can_read_cafe_catalog_as(c.id,i.viewer)')
    .match(/as \$\$([\s\S]*?)\$\$;/i)[1]
  eq((await db.query('select prosrc from pg_proc where oid=$1::regprocedure', [signature])).rows[0].prosrc,
    expectedBody, 'repair body must match the canonical source plus catalog admission gate')
  await db.exec(await fs.readFile(migrationURL, 'utf8'))
  eq(await security(), afterSecurity, 'repeat repair must preserve all function metadata and grants')
  eq(await fingerprints(), beforeData, 'repeat repair must leave fixture data unchanged')
  await db.exec(await fs.readFile(new URL('../../supabase/tests/cafe_summary_authority_contract.sql', import.meta.url), 'utf8'))
  checks++
  console.log(`PASS cafe summary authority repair: ${checks} permission, visibility, aggregate, grant and preservation checks`)
} catch (error) {
  console.error(`FAIL cafe summary authority ${beforeFix ? 'before-fix RED' : 'contract'}: ${error.code ?? ''} ${error.message}`)
  process.exitCode = 1
} finally {
  await db.close()
}
