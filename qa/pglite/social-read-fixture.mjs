import { readFile } from 'node:fs/promises';

// Exercise production SQL in isolation. PGlite and stock PostgreSQL don't ship
// the hosted queue or scheduler. These stand-ins expose their SQL contracts,
// transaction visibility and locks without credentials or any network access.
const sql = (name) => readFile(new URL('../../supabase/migrations/' + name, import.meta.url), 'utf8');
export const monthlyPilotSQL = () => sql('20261231175100_social_read_monthly_pilot.sql');
export async function socialFixture({beforeMonthlyPilot = false} = {}) {
  const budget = await sql('20261222163635_private_social_read_budget.sql');
  const queue = await sql('20261231000000_intelligent_social_read.sql');
  return `
create role anon; create role authenticated; create role service_role;
create schema auth; create schema private; create schema pgmq; create schema cron;
create table auth.users(id uuid primary key, deleted_at timestamptz);
create function private.is_live_account_as(uuid) returns boolean language sql
as $$select exists(select from auth.users where id=$1 and deleted_at is null)$$;
create schema vault; create schema net;
create table vault.decrypted_secrets(name text primary key,decrypted_secret text);
create table net.calls(endpoint text, payload jsonb);
create function net.http_post(url text,headers jsonb,body jsonb,timeout_milliseconds integer) returns bigint
language plpgsql as $$ begin
  assert headers->>'Authorization' = ('Bearer ' || repeat('s',32));
  insert into net.calls values(url,body);
  return 1;
end $$;
create table cron.jobs (name text primary key, spec text, command text);
create function cron.schedule(text,text,text) returns void language sql
as $$insert into cron.jobs values ($1,$2,$3)$$;
create table pgmq.q_mugshot_social(msg_id bigserial primary key, message jsonb, vt timestamptz default clock_timestamp());
create table pgmq.a_mugshot_social(like pgmq.q_mugshot_social);
create function pgmq.create(text) returns void language plpgsql as $$begin assert $1='mugshot_social';end$$;
create function pgmq.send(text,jsonb) returns setof bigint language sql as $$
  insert into pgmq.q_mugshot_social (message) values ($2) returning msg_id
$$;
create function pgmq.read(text,integer,integer) returns setof pgmq.q_mugshot_social language sql as $$
  update pgmq.q_mugshot_social set vt=clock_timestamp()+make_interval(secs=>$2) where msg_id in
    (select msg_id from pgmq.q_mugshot_social where vt<=clock_timestamp() order by msg_id limit $3 for update skip locked)
    returning *
$$;
create function pgmq.delete(text,bigint) returns boolean language sql as $$
  with d as (delete from pgmq.q_mugshot_social where msg_id=$2 returning msg_id) select exists(select from d)
$$;
${budget}
${queue.replace('create extension if not exists pgmq cascade;','')}
${beforeMonthlyPilot ? '' : await monthlyPilotSQL()}
`;
}
