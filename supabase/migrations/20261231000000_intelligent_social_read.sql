begin;

-- Supabase Queues holds only random handles. Private evidence never travels in a
-- queue, cron command, worker request log or dead-letter archive.
create extension if not exists pgmq cascade;
select pgmq.create('mugshot_social');
revoke all on pgmq.q_mugshot_social, pgmq.a_mugshot_social from public, anon, authenticated, service_role;

-- Enabling the function does not expand the existing pilot. Only an explicit
-- operator change to release mode opens admission beyond the pilot roster.
create table private.social_read_policy (
  singleton boolean primary key default true check (singleton),
  mode text not null check (mode in ('off','pilot','release'))
);
insert into private.social_read_policy(mode) values ('pilot');
create table private.social_read_months (
  period date primary key,
  used_micros bigint not null default 0 check (used_micros between 0 and 25000000)
);
-- Keep the per-account replay fence if the grant is rotated. The anonymous
-- monthly total survives account erasure.
create table private.social_read_charges (
  actor uuid references auth.users(id) on delete cascade,
  job uuid,
  period date not null references private.social_read_months(period),
  billed_micros integer check (billed_micros between 1 and 10000),
  primary key(actor,job)
);
-- A version is generated anew on every opt-in. Remember revocations even if
-- they arrive before a delayed authorization request.
create table private.social_read_permissions (
  actor uuid references auth.users(id) on delete cascade,
  version uuid,
  enabled boolean not null,
  primary key(actor,version)
);
create unique index social_read_active_permission on private.social_read_permissions(actor) where enabled;
create table private.social_read_jobs (
  actor uuid not null,
  job uuid not null,
  version uuid not null,
  handle uuid not null unique default gen_random_uuid(),
  state text not null check (state in ('queued','processing','finished','cancelled','failed','expired','limited')),
  evidence_digest bytea,
  evidence jsonb check (octet_length(evidence::text) <= 1150000),
  result jsonb check (octet_length(result::text) <= 131072),
  lease uuid,
  lease_until timestamptz,
  message_id bigint,
  created_at timestamptz not null default clock_timestamp(),
  expires_at timestamptz not null default clock_timestamp()+interval '24 hours',
  primary key(actor,job),
  foreign key(actor,version) references private.social_read_permissions(actor,version) on delete cascade,
  constraint social_read_evidence_lifetime check ((state='queued')=(evidence is not null)),
  constraint social_read_result_lifetime check ((state='finished')=(result is not null))
);
create index social_read_active_expiry on private.social_read_jobs(expires_at)
  where state in ('queued','processing','finished');
create index social_read_active_actor on private.social_read_jobs(actor,created_at);
alter table private.social_read_policy enable row level security;
alter table private.social_read_months enable row level security;
alter table private.social_read_charges enable row level security;
alter table private.social_read_permissions enable row level security;
alter table private.social_read_jobs enable row level security;
revoke all on private.social_read_policy,private.social_read_months,private.social_read_charges,
  private.social_read_permissions,private.social_read_jobs from public,anon,authenticated,service_role;

-- Serialize intake, cancel, revocation and the last check before dispatch for
-- one owner. The UTC month row separately serializes the global spend cap.
create function private.social_read_lock(p_actor uuid) returns void
language sql set search_path='' as $$
  select pg_advisory_xact_lock(hashtextextended('social-read:'||p_actor::text,0))
$$;

create function private.social_read_available(p_actor uuid) returns boolean
language sql stable set search_path='' as $$
  select exists (
    select from private.social_read_policy p
    where p.mode='release' or (p.mode='pilot' and exists (
      select from private.social_read_budget b where b.actor=p_actor
        and b.expires_at>clock_timestamp() and cardinality(b.jobs)<b.allowance
    ))
  )
$$;

-- Bounded Luna request. At most 65,536 input tokens (8 KiB of text and
-- four 768px frames with wrappers), 1,800 output tokens at the standard
-- 125/500 nanodollars worst case, rounded up to 10,000 microdollars.
-- An interrupted attempt retains the hold. No automatic retry can re-spend it.
create or replace function public.reserve_social_read_v1(p_actor uuid,p_job uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  v_mode text;
  v_cap integer;
  v_period date;
begin
  perform private.social_read_lock(p_actor);
  if private.is_live_account_as(p_actor) is not true then return false; end if;
  select mode into v_mode from private.social_read_policy where singleton for share;
  if not private.social_read_available(p_actor) then return false; end if;
  v_cap := case v_mode when 'release' then 25000000 else 5000000 end;
  v_period := date_trunc('month',clock_timestamp() at time zone 'UTC')::date;
  if p_job is null then
    return not exists (select from private.social_read_months where period=v_period and used_micros>v_cap-10000);
  end if;
  if exists(select from private.social_read_charges where actor=p_actor and job=p_job) then return false; end if;
  insert into private.social_read_months(period) values (v_period) on conflict do nothing;
  perform from private.social_read_months where period=v_period and used_micros<=v_cap-10000 for update;
  if not found then return false; end if;
  if v_mode='pilot' then
    update private.social_read_budget set jobs=array_append(jobs,p_job)
      where actor=p_actor and expires_at>clock_timestamp() and cardinality(jobs)<allowance and not (p_job=any(jobs));
    if not found then return false; end if;
  end if;
  insert into private.social_read_charges(actor,job,period) values(p_actor,p_job,v_period);
  update private.social_read_months set used_micros=used_micros+10000 where period=v_period;
  return true;
end $$;

create function public.settle_social_read_v2(p_actor uuid,p_job uuid,p_micros integer)
returns void language plpgsql security definer set search_path='' as $$
declare v_period date;
begin
  if p_micros is null or p_micros not between 1 and 10000 then return; end if;
  update private.social_read_charges set billed_micros=p_micros
    where actor=p_actor and job=p_job and billed_micros is null returning period into v_period;
  if found then
    update private.social_read_months set used_micros=used_micros-10000+p_micros where period=v_period;
  end if;
end $$;

create function public.social_read_command_v2(
  p_actor uuid,p_version uuid,p_action text,p_job uuid default null,
  p_enabled boolean default null,p_evidence jsonb default null
) returns jsonb language plpgsql security definer set search_path='' as $$
declare
  v_job private.social_read_jobs%rowtype;
  v_enabled boolean;
begin
  perform private.social_read_lock(p_actor);
  if p_version is null or private.is_live_account_as(p_actor) is not true then return '{"state":"forbidden"}'; end if;
  select enabled into v_enabled from private.social_read_permissions where actor=p_actor and version=p_version;
  if p_action='consent' then
    if p_enabled is null or (p_enabled and v_enabled is false) then return '{"state":"forbidden"}'; end if;
    if p_enabled and v_enabled then return '{"state":"enabled"}'; end if;
    if p_enabled and not private.social_read_available(p_actor) then return '{"state":"limited"}'; end if;
    -- A repeated revoke of a former version cannot turn off a newer opt-in.
    update private.social_read_permissions set enabled=false where actor=p_actor and (p_enabled or version=p_version);
    insert into private.social_read_permissions(actor,version,enabled)
      values(p_actor,p_version,p_enabled) on conflict do nothing;
    update private.social_read_jobs set state='cancelled',evidence=null,evidence_digest=null,result=null
      where actor=p_actor and (p_enabled or version=p_version) and state in ('queued','processing','finished');
    return jsonb_build_object('state',case when p_enabled then 'enabled' else 'disabled' end);
  end if;
  if v_enabled is not true or p_job is null then return '{"state":"forbidden"}'; end if;
  select * into v_job from private.social_read_jobs where actor=p_actor and job=p_job for update;
  if found and v_job.version<>p_version then return '{"state":"forbidden"}'; end if;
  if p_action='cancel' then
    -- Fence cancellation even if a background file upload has not arrived.
    insert into private.social_read_jobs(actor,job,version,state) values(p_actor,p_job,p_version,'cancelled')
      on conflict(actor,job) do update set state='cancelled',evidence=null,evidence_digest=null,result=null;
    return '{"state":"cancelled"}';
  end if;
  if v_job.job is not null then
    if v_job.expires_at<=clock_timestamp() or (p_action='ack' and v_job.state='finished') then
      update private.social_read_jobs set state='expired',evidence=null,evidence_digest=null,result=null where handle=v_job.handle;
      return '{"state":"expired"}';
    end if;
    -- Returning findings against a changed item order would point every
    -- evidence reference at the wrong text or image.
    if p_action='enqueue' and v_job.evidence_digest is not null and
      v_job.evidence_digest is distinct from sha256(convert_to(p_evidence::text,'UTF8')) then
      return '{"state":"conflict"}';
    end if;
    if v_job.state='finished' then return jsonb_build_object('state','finished','result',v_job.result); end if;
    return jsonb_build_object('state',v_job.state);
  end if;
  if p_action<>'enqueue' then return '{"state":"missing"}'; end if;
  if p_evidence is null or jsonb_typeof(p_evidence)<>'array' or jsonb_array_length(p_evidence) not between 1 and 24 then
    return '{"state":"forbidden"}';
  end if;
  if not public.reserve_social_read_v1(p_actor,null)
     or exists(select from private.social_read_charges where actor=p_actor and job=p_job)
     or (select count(*) from private.social_read_jobs where actor=p_actor and state in ('queued','processing','finished'))>=64 then
    return '{"state":"limited"}';
  end if;
  insert into private.social_read_jobs(actor,job,version,state,evidence,evidence_digest)
    values(p_actor,p_job,p_version,'queued',p_evidence,sha256(convert_to(p_evidence::text,'UTF8'))) returning * into v_job;
  perform pgmq.send('mugshot_social',jsonb_build_object('handle',v_job.handle));
  return '{"state":"queued"}';
end $$;

-- A claim can be retried until dispatch wins. A leased worker must present
-- its token again after evidence validation, immediately before calling OpenAI.
create function public.claim_social_read_v2() returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  v_message record;
  v_job private.social_read_jobs%rowtype;
begin
  for i in 1..16 loop
    select * into v_message from pgmq.read('mugshot_social',90,1);
    if not found then return null; end if;
    update private.social_read_jobs j
      set lease=gen_random_uuid(),lease_until=clock_timestamp()+interval '80 seconds',message_id=v_message.msg_id
      where j.handle=(v_message.message->>'handle')::uuid and j.state='queued' and j.expires_at>clock_timestamp()
      and private.is_live_account_as(j.actor) and exists (
        select from private.social_read_permissions c where c.actor=j.actor and c.version=j.version and c.enabled
      ) returning * into v_job;
    if found then
      return jsonb_build_object('handle',v_job.handle,'lease',v_job.lease,'evidence',v_job.evidence);
    end if;
    perform pgmq.delete('mugshot_social',v_message.msg_id);
  end loop;
  return null;
end $$;

create function public.dispatch_social_read_v2(p_handle uuid,p_lease uuid,p_valid boolean) returns boolean
language plpgsql security definer set search_path='' as $$
declare
  v_job private.social_read_jobs%rowtype;
  v_state text;
begin
  select * into v_job from private.social_read_jobs where handle=p_handle and state='queued'
    and lease=p_lease and lease_until>clock_timestamp();
  if not found then return false; end if;
  perform private.social_read_lock(v_job.actor);
  -- Take queue locks before job row locks, as in claim. Roll back a deletion
  -- if another worker's lease superseded this one while waiting.
  if not pgmq.delete('mugshot_social',v_job.message_id) then return false; end if;
  select * into v_job from private.social_read_jobs where handle=p_handle for update;
  if not found or v_job.state<>'queued' then return false; end if;
  if v_job.lease is distinct from p_lease or v_job.lease_until<=clock_timestamp() then
    raise exception 'social lease expired';
  end if;
  if p_valid is not true then v_state:='failed';
  elsif v_job.expires_at<=clock_timestamp() then v_state:='expired';
  elsif private.is_live_account_as(v_job.actor) is not true or not exists (
    select from private.social_read_permissions where actor=v_job.actor and version=v_job.version and enabled
  ) then v_state:='cancelled';
  elsif public.reserve_social_read_v1(v_job.actor,v_job.job) then v_state:='processing';
  else v_state:='limited'; end if;
  update private.social_read_jobs set state=v_state,evidence=null,
    evidence_digest=case when v_state='processing' then evidence_digest end, lease_until=clock_timestamp()+interval '2 minutes'
    where handle=p_handle;
  return v_state='processing';
end $$;

create function public.complete_social_read_v2(p_handle uuid,p_lease uuid,p_result jsonb,p_micros integer)
returns void language plpgsql security definer set search_path='' as $$
declare
  v_job private.social_read_jobs%rowtype;
begin
  select * into v_job from private.social_read_jobs where handle=p_handle and lease=p_lease;
  if not found then return; end if;
  perform private.social_read_lock(v_job.actor);
  -- Cancellation can race an in-flight charge. Settle usage, but do not
  -- restore results or overwrite any newer state.
  perform public.settle_social_read_v2(v_job.actor,v_job.job,p_micros);
  update private.social_read_jobs set
    state=case when p_result is null then 'failed' else 'finished' end,
    result=p_result, evidence_digest=case when p_result is not null then evidence_digest end,
    lease=null,lease_until=null
    where handle=p_handle and state='processing' and lease=p_lease
    and expires_at>clock_timestamp() and lease_until>clock_timestamp()
    and private.is_live_account_as(v_job.actor) and exists (
      select from private.social_read_permissions where actor=v_job.actor and version=v_job.version and enabled
    );
end $$;

-- A scheduled sweep is independent of the AI switch and does not require
-- an active iPhone. Unrecoverable post-dispatch timeouts keep their charge.
create function private.sweep_social_reads() returns void language plpgsql security definer set search_path='' as $$
begin
  update private.social_read_jobs set state='expired',evidence=null,evidence_digest=null,result=null
    where state in ('queued','processing','finished')
      and (expires_at<=clock_timestamp()+interval '1 minute' or private.is_live_account_as(actor) is not true);
  update private.social_read_jobs set state='failed',evidence_digest=null
    where state='processing' and lease_until<=clock_timestamp();
end $$;

-- Vault holds the worker's dedicated bearer. The job contains no key, actor
-- or evidence. A missing worker configuration never sends a request.
create function private.wake_social_reader() returns void language plpgsql security definer set search_path='' as $$
declare
  worker_url text;
  worker_secret text;
begin
  if not exists(select from private.social_read_policy where mode<>'off') or
     not exists(select from pgmq.q_mugshot_social where vt<=clock_timestamp()) then return; end if;
  select decrypted_secret into worker_url from vault.decrypted_secrets where name='mugshot_social_read_worker_url';
  select decrypted_secret into worker_secret from vault.decrypted_secrets where name='mugshot_social_read_worker_secret';
  if worker_url is null or worker_url !~ '^https://[a-z]{20}\.supabase\.co/functions/v1/process-social-post$'
    or worker_secret is null or length(worker_secret) not between 32 and 512 then return; end if;
  perform net.http_post(url:=worker_url,
    headers:=jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||worker_secret),
    body:='{}'::jsonb,timeout_milliseconds:=55000);
end $$;

revoke all on function private.social_read_lock(uuid),private.social_read_available(uuid),
  private.sweep_social_reads(),private.wake_social_reader() from public,anon,authenticated,service_role;
revoke all on function public.reserve_social_read_v1(uuid,uuid),public.settle_social_read_v2(uuid,uuid,integer),
  public.social_read_command_v2(uuid,uuid,text,uuid,boolean,jsonb),public.claim_social_read_v2(),
  public.dispatch_social_read_v2(uuid,uuid,boolean),public.complete_social_read_v2(uuid,uuid,jsonb,integer)
  from public,anon,authenticated;
grant execute on function public.reserve_social_read_v1(uuid,uuid),public.settle_social_read_v2(uuid,uuid,integer),
  public.social_read_command_v2(uuid,uuid,text,uuid,boolean,jsonb),public.claim_social_read_v2(),
  public.dispatch_social_read_v2(uuid,uuid,boolean),public.complete_social_read_v2(uuid,uuid,jsonb,integer)
  to service_role;

-- Require pg_cron so the purge cannot silently be omitted by a rollout.
select cron.schedule('mugshot-social-sweep-v2','* * * * *','select private.sweep_social_reads()');
select cron.schedule('mugshot-social-worker-v2','* * * * *','select private.wake_social_reader()');
commit;
