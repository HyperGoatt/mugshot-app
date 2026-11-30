begin;

-- Optional metadata on the existing fenced result; old workers ignore it and
-- new workers fall back to text if running against an older database.
alter function public.revalidate_reflection_reminder_delivery_v1(uuid,uuid,bigint) rename to rich_push_base_reflection_revalidation;
alter function public.rich_push_base_reflection_revalidation(uuid,uuid,bigint) set schema private;
revoke all on function private.rich_push_base_reflection_revalidation(uuid,uuid,bigint) from public,anon,authenticated,service_role;
create function public.revalidate_reflection_reminder_delivery_v1(p_delivery_id uuid,p_claim_token uuid,p_lease_version bigint)
returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; route_expiry timestamptz; begin
  perform private.mugsy_require_service();
  result:=private.rich_push_base_reflection_revalidation(p_delivery_id,p_claim_token,p_lease_version);
  if result->>'eligible'='true' then
    select o.created_at+interval '90 days' into route_expiry
      from private.reflection_reminder_deliveries d join private.reflection_reminder_occurrences o on o.id=d.occurrence_id
      where d.id=p_delivery_id and d.status='processing' and d.claim_token=p_claim_token and d.lease_version=p_lease_version;
    if route_expiry is not null then result:=result||jsonb_build_object('route_expires_at',route_expiry); end if;
  end if;
  return result;
end $$;
revoke all on function public.revalidate_reflection_reminder_delivery_v1(uuid,uuid,bigint) from public,anon,authenticated;
grant execute on function public.revalidate_reflection_reminder_delivery_v1(uuid,uuid,bigint) to service_role;

alter table private.mugsy_opportunities add column diagnostic boolean not null default false;
-- Operators insert one reviewed grant, never a client-facing recipient/copy
-- request. It cannot enroll an account or change the global SHADOW controls.
create table private.mugsy_owner_previews (
  id uuid primary key,
  user_id uuid not null unique references public.users(id) on delete cascade,
  device_record_id uuid references public.user_devices(id) on delete set null,
  installation_id uuid not null,
  environment text not null check(environment in ('sandbox','production')),
  occurrence_id uuid not null unique,
  template_id text not null check(template_id='second_memory_1'),
  nonce_sha256 text not null check(nonce_sha256~'^[a-f0-9]{64}$'),
  preference_revision bigint not null,
  internal_only boolean not null check(internal_only),
  requested_consent_at timestamptz not null,
  os_permission_confirmed_at timestamptz not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  consumed_at timestamptz,
  claimed_token_sha256 text check(claimed_token_sha256 is null or claimed_token_sha256~'^[a-f0-9]{64}$'),
  outcome text check(outcome in ('processing','accepted','unknown','failed','cancelled')),
  completed_at timestamptz,
  check(expires_at>created_at and expires_at<=created_at+interval '15 minutes'),
  check(requested_consent_at<=created_at and os_permission_confirmed_at<=created_at)
);
alter table private.mugsy_owner_previews enable row level security;
revoke all on private.mugsy_owner_previews from public,anon,authenticated;

-- Never hand a diagnostic to ordinary claiming, lease cleanup, copy rotation
-- or fatigue/episode inference. It still counts in real attention budgets.
do $$ declare source text; begin
  source:=pg_get_functiondef('public.claim_mugsy_batch_v1(integer)'::regprocedure);
  if strpos(source,'where q.status in')=0 or strpos(source,'where q.id=o.id and q.status in')=0 or strpos(source,'where q.user_id=o.user_id and q.id<>o.id')=0 then raise exception 'Mugsy claim source drift'; end if;
  source:=replace(source,'where q.status in','where not q.diagnostic and q.status in');
  source:=replace(source,'where q.id=o.id and q.status in','where q.id=o.id and not q.diagnostic and q.status in');
  source:=replace(source,'where q.user_id=o.user_id and q.id<>o.id','where not q.diagnostic and q.user_id=o.user_id and q.id<>o.id');
  execute source;
  source:=pg_get_functiondef('public.enqueue_mugsy_opportunities_v1(timestamptz)'::regprocedure);
  if strpos(source,'where status=''processing''')=0 or strpos(source,'where status in (''candidate'',''reserved'')')=0 or strpos(source,'where o.id=l.opportunity_id and o.status=''unknown''')=0 or strpos(source,'delete from private.mugsy_opportunities where created_at')=0 then raise exception 'Mugsy cleanup source drift'; end if;
  source:=replace(source,'where status=''processing''','where not diagnostic and status=''processing''');
  source:=replace(source,'where status in (''candidate'',''reserved'')','where not diagnostic and status in (''candidate'',''reserved'')');
  source:=replace(source,'where o.id=l.opportunity_id and o.status=''unknown''','where not o.diagnostic and o.id=l.opportunity_id and o.status=''unknown''');
  source:=replace(source,'delete from private.mugsy_opportunities where created_at',
    'delete from private.mugsy_owner_previews where created_at<p_now-interval ''90 days'' and expires_at<p_now; delete from private.mugsy_opportunities where created_at');
  execute source;
  source:=pg_get_functiondef('private.mugsy_suppression_reason(uuid,text,timestamptz,uuid)'::regprocedure);
  if strpos(source,'join private.mugsy_opportunities o on o.id=l.opportunity_id')=0 or strpos(source,'and l.charged_at>coalesce(last_save,s.logging_resumed_at,p.created_at);')=0 then raise exception 'Mugsy fatigue source drift'; end if;
  source:=replace(source,'join private.mugsy_opportunities o on o.id=l.opportunity_id','join private.mugsy_opportunities o on o.id=l.opportunity_id and not o.diagnostic');
  source:=replace(source,'and l.charged_at>coalesce(last_save,s.logging_resumed_at,p.created_at);',
    'and not exists(select 1 from private.mugsy_opportunities diagnostic where diagnostic.id=l.opportunity_id and diagnostic.diagnostic) and l.charged_at>coalesce(last_save,s.logging_resumed_at,p.created_at);');
  execute source;
  source:=pg_get_functiondef('public.revalidate_mugsy_delivery_v1(uuid,uuid,bigint,text)'::regprocedure);
  if strpos(source,'where q.user_id=o.user_id and q.id<>o.id')=0 then raise exception 'Mugsy rotation source drift'; end if;
  source:=replace(source,'where q.user_id=o.user_id and q.id<>o.id','where not q.diagnostic and q.user_id=o.user_id and q.id<>o.id');
  execute source;
end $$;

create function private.mugsy_owner_preview_rejection(p_grant private.mugsy_owner_previews,p_existing uuid default null)
returns text language plpgsql security definer set search_path='' as $$
declare p private.mugsy_preferences; c private.mugsy_delivery_control; local_now timestamp; n integer; minute integer; begin
  select * into p from private.mugsy_preferences where user_id=p_grant.user_id;
  select * into c from private.mugsy_delivery_control where singleton;
  if p.user_id is null or c.mode is distinct from 'shadow' then return 'shadow_required'; end if;
  if p_grant.expires_at<=clock_timestamp() or p_grant.created_at>clock_timestamp()
    or p_grant.os_permission_confirmed_at<clock_timestamp()-interval '15 minutes'
    or p_grant.requested_consent_at<clock_timestamp()-interval '1 day' then return 'grant_expired'; end if;
  if not private.is_live_account_as(p_grant.user_id) or not private.activity_recipient_is_eligible_v2(p_grant.user_id)
    or exists(select 1 from private.moderation_actions a where a.subject_kind='user' and a.subject_id=p_grant.user_id
      and a.action_kind='account_suspended' and a.revoked_at is null and a.starts_at<=clock_timestamp()+interval '30 seconds'
      and (a.ends_at is null or a.ends_at>clock_timestamp())) then return 'account_unavailable'; end if;
  if not exists(select 1 from public.user_devices d where d.id=p_grant.device_record_id and d.user_id=p_grant.user_id
    and d.device_id=p_grant.installation_id and d.environment=p_grant.environment and d.disabled_at is null
    and d.platform='ios' and d.mugsy_capability_version>=1 and d.last_seen_at>clock_timestamp()-interval '1 day'
    and d.push_token~'^[a-fA-F0-9]{64,200}$') then return 'device_unavailable'; end if;
  if p.revision<>p_grant.preference_revision then return 'preferences_changed'; end if;
  if p.pace='off' or p.paused_indefinitely or p.paused_until>clock_timestamp() or exists(select 1 from private.mugsy_attention_state s
    where s.user_id=p.user_id and s.automatic_pause_until>clock_timestamp()) then return 'paused'; end if;
  if 'second_memory'=any(c.disabled_kinds) or c.circuit_until>clock_timestamp() then return 'category_unavailable'; end if;
  if exists(select 1 from private.mugsy_direct_receipts d where d.user_id=p.user_id and d.created_at>clock_timestamp()-interval '12 hours') then return 'recent_direct_activity'; end if;
  if exists(select 1 from private.mugsy_attention_state s where s.user_id=p.user_id and (s.active_until>clock_timestamp() or s.composing_until>clock_timestamp()))
    or exists(select 1 from public.user_devices d where d.user_id=p.user_id and d.disabled_at is null and (d.mugsy_active_until>clock_timestamp() or d.mugsy_composing_until>clock_timestamp())) then return 'currently_active'; end if;
  if p.timezone_name is null or not exists(select 1 from pg_catalog.pg_timezone_names where name=p.timezone_name) then return 'timezone_missing'; end if;
  local_now:=clock_timestamp() at time zone p.timezone_name;
  minute:=extract(hour from local_now)::integer*60+extract(minute from local_now)::integer;
  if minute<p.window_start_minute or minute>=p.window_end_minute then return 'quiet_hours'; end if;
  -- Real optional accounting is deliberately independent of the global shadow
  -- ledger. A diagnostic charge never spends hypothetical shadow allowance.
  select count(*) into n from private.mugsy_attention_ledger l where l.user_id=p.user_id and not l.shadow
    and l.opportunity_id is distinct from p_existing and l.charged_at>clock_timestamp()-interval '168 hours';
  if n>=(case when p.pace='light' then 1 else 3 end) then return 'weekly_budget'; end if;
  if exists(select 1 from private.mugsy_attention_ledger l where l.user_id=p.user_id and not l.shadow
    and l.opportunity_id is distinct from p_existing and l.charged_at>clock_timestamp()-interval '48 hours') then return 'spacing'; end if;
  if exists(select 1 from private.mugsy_attention_ledger l where l.user_id=p.user_id and not l.shadow
    and l.opportunity_id is distinct from p_existing and (l.charged_at at time zone p.timezone_name)::date=local_now::date) then return 'local_day_limit'; end if;
  select count(*) into n from private.mugsy_attention_ledger l where l.user_id=p.user_id and not l.shadow
    and l.opportunity_id is distinct from p_existing and l.charged_at>clock_timestamp()-interval '168 hours'
    and l.kind in ('first_memory','second_memory','return_memory','home_memory','repeat_memory','photo_memory','nearby');
  if n>=2 then return 'logging_budget'; end if;
  return null;
end $$;

create function public.claim_mugsy_owner_preview_v1(p_grant_id uuid,p_nonce text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare g private.mugsy_owner_previews; owner_id uuid; why text; o private.mugsy_opportunities; device public.user_devices; begin
  perform private.mugsy_require_service();
  if p_nonce is null or p_nonce!~'^[a-f0-9]{64}$' then return jsonb_build_object('eligible',false,'reason','grant_unavailable'); end if;
  select user_id into owner_id from private.mugsy_owner_previews where id=p_grant_id;
  perform 1 from private.mugsy_preferences where user_id=owner_id for update;
  select * into g from private.mugsy_owner_previews where id=p_grant_id for update;
  if not found or g.nonce_sha256<>encode(sha256(convert_to(p_nonce,'UTF8')),'hex') then
    return jsonb_build_object('eligible',false,'reason','grant_unavailable'); end if;
  if g.consumed_at is not null then return jsonb_build_object('eligible',false,'reason','already_consumed'); end if;
  -- Lock and bind the exact token read for this single network attempt. A
  -- later registration refresh may rotate the token on this same row.
  select * into device from public.user_devices where id=g.device_record_id and user_id=g.user_id for update;
  why:=private.mugsy_owner_preview_rejection(g);
  if why is null and exists(select 1 from private.mugsy_opportunities where id=g.occurrence_id) then why:='occurrence_unavailable'; end if;
  if why is not null then return jsonb_build_object('eligible',false,'reason',why); end if;
  insert into private.mugsy_opportunities(id,user_id,opportunity_key,kind,priority,scheduled_at,expires_at,
    device_record_id,preference_revision,status,reason,template_id,deep_link,claim_token,lease_version,attempt_count,claimed_at,diagnostic)
  values(g.occurrence_id,g.user_id,'owner-preview:'||g.id::text,'second_memory',0,clock_timestamp(),g.expires_at,
    g.device_record_id,g.preference_revision,'processing','internal_owner_preview',g.template_id,'mugshot://mugsy/log',gen_random_uuid(),1,1,clock_timestamp(),true)
  returning * into o;
  insert into private.mugsy_attention_ledger(opportunity_id,user_id,kind,device_record_id,charged_at,outcome)
    values(o.id,g.user_id,'second_memory',g.device_record_id,clock_timestamp(),'reserved');
  update private.mugsy_owner_previews set consumed_at=clock_timestamp(),outcome='processing',
    claimed_token_sha256=encode(sha256(convert_to(device.push_token,'UTF8')),'hex') where id=g.id;
  return jsonb_build_object('eligible',true,'delivery',jsonb_build_object(
    'delivery_id',o.id,'recipient_id',g.user_id,'device_record_id',g.device_record_id,
    'push_token',device.push_token,'environment',g.environment,
    'kind',o.kind,'deep_link',o.deep_link,'expires_at',o.expires_at,'route_expires_at',o.created_at+interval '90 days',
    'claim_token',o.claim_token,'lease_version',o.lease_version,'attempt_count',1,'used_template_ids','[]'::jsonb));
end $$;

create function public.revalidate_mugsy_owner_preview_v1(p_grant_id uuid,p_claim_token uuid,p_lease_version bigint) returns jsonb
language plpgsql security definer set search_path='' as $$
declare g private.mugsy_owner_previews; owner_id uuid; o private.mugsy_opportunities; why text; device public.user_devices; begin
  perform private.mugsy_require_service();
  select user_id into owner_id from private.mugsy_owner_previews where id=p_grant_id;
  perform 1 from private.mugsy_preferences where user_id=owner_id for update;
  select * into g from private.mugsy_owner_previews where id=p_grant_id and consumed_at is not null and outcome='processing' for update;
  if not found then return jsonb_build_object('eligible',false); end if;
  select * into o from private.mugsy_opportunities where id=g.occurrence_id and user_id=g.user_id and diagnostic
    and status='processing' and claim_token=p_claim_token and lease_version=p_lease_version for update;
  if not found or o.dispatch_started_at is not null then return jsonb_build_object('eligible',false); end if;
  select * into device from public.user_devices where id=g.device_record_id and user_id=g.user_id for update;
  why:=private.mugsy_owner_preview_rejection(g,o.id);
  if why is null and (g.claimed_token_sha256 is null or g.claimed_token_sha256 is distinct from
    encode(sha256(convert_to(device.push_token,'UTF8')),'hex')) then why:='device_token_changed'; end if;
  if why is not null then
    update private.mugsy_opportunities set status='cancelled',reason=why,claim_token=null,completed_at=clock_timestamp() where id=o.id;
    update private.mugsy_owner_previews set outcome='cancelled',completed_at=clock_timestamp() where id=g.id;
    update private.mugsy_attention_ledger set outcome='cancelled' where opportunity_id=o.id;
    return jsonb_build_object('eligible',false,'reason',why);
  end if;
  update private.mugsy_opportunities set dispatch_started_at=clock_timestamp() where id=o.id;
  return jsonb_build_object('eligible',true);
end $$;

create function public.complete_mugsy_owner_preview_v1(p_grant_id uuid,p_claim_token uuid,p_lease_version bigint,p_outcome text) returns boolean
language plpgsql security definer set search_path='' as $$
declare g private.mugsy_owner_previews; o private.mugsy_opportunities; state text; begin
  perform private.mugsy_require_service();
  if p_outcome not in ('succeeded','unknown','terminal','retryable','unregistered') then raise exception 'invalid outcome' using errcode='22023'; end if;
  select * into g from private.mugsy_owner_previews where id=p_grant_id for update;
  if not found then return false; end if;
  select * into o from private.mugsy_opportunities where id=g.occurrence_id and user_id=g.user_id and diagnostic
    and status='processing' and claim_token=p_claim_token and lease_version=p_lease_version and dispatch_started_at is not null for update;
  if not found then return false; end if;
  state:=case p_outcome when 'succeeded' then 'accepted' when 'unknown' then 'unknown' else 'failed' end;
  update private.mugsy_opportunities set status=state,completed_at=clock_timestamp(),claim_token=null,reason='internal_owner_preview' where id=o.id;
  update private.mugsy_attention_ledger set outcome=state where opportunity_id=o.id;
  update private.mugsy_owner_previews set outcome=state,completed_at=clock_timestamp() where id=g.id;
  if p_outcome='unregistered' then update public.user_devices set disabled_at=clock_timestamp()
    where id=g.device_record_id and user_id=g.user_id and device_id=g.installation_id and environment=g.environment
      and encode(sha256(convert_to(push_token,'UTF8')),'hex')=g.claimed_token_sha256; end if;
  return true;
end $$;

-- Diagnostics must not enter retention claims or ordinary sender-volume rows.
alter function public.mugsy_retention_report_v1(uuid[],timestamptz) rename to owner_preview_base_retention_report;
alter function public.owner_preview_base_retention_report(uuid[],timestamptz) set schema private;
create function public.mugsy_retention_report_v1(p_excluded_user_ids uuid[] default '{}',p_now timestamptz default now()) returns jsonb
language plpgsql security definer set search_path='' as $$ begin
  perform private.mugsy_require_service();
  return private.owner_preview_base_retention_report(coalesce(p_excluded_user_ids,'{}')||
    array(select user_id from private.mugsy_owner_previews),p_now);
end $$;
create or replace function public.mugsy_operator_report_v1() returns jsonb language plpgsql security definer set search_path='' as $$ begin
  perform private.mugsy_require_service(); return jsonb_build_object(
    'mode',(select mode from private.mugsy_delivery_control where singleton),
    'shadow_started_at',(select shadow_started_at from private.mugsy_delivery_control where singleton),
    'decisions',coalesce((select jsonb_agg(t) from(select kind,status,reason,count(*) as count from private.mugsy_opportunities
      where not diagnostic and created_at>now()-interval '7 days' group by kind,status,reason)t),'[]'::jsonb),
    'internal_owner_previews',coalesce((select jsonb_agg(t) from(select outcome,count(*) as count from private.mugsy_owner_previews group by outcome)t),'[]'::jsonb),
    'guardrails',jsonb_build_object('weekly_limit',3,'light_limit',1,'spacing_hours',48,'retention_days',90));
end $$;
do $$ declare f record; begin
  for f in select p.oid::regprocedure as signature,n.nspname as namespace from pg_proc p join pg_namespace n on n.oid=p.pronamespace
    where p.proname in ('mugsy_owner_preview_rejection','owner_preview_base_retention_report','claim_mugsy_owner_preview_v1',
      'revalidate_mugsy_owner_preview_v1','complete_mugsy_owner_preview_v1','mugsy_retention_report_v1','mugsy_operator_report_v1') loop
    execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
    if f.namespace='public' then execute format('grant execute on function %s to service_role',f.signature); end if;
  end loop;
end $$;
notify pgrst,'reload schema';
commit;
