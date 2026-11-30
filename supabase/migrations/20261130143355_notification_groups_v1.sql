begin;

-- A registration/startup read is not consent. Change only future rows: keep
-- existing stored choices and explicit legacy setter opt-ins unchanged.
alter table public.notification_preferences alter column push_enabled set default false;

-- The two user choices are independent. The legacy push_enabled column is now
-- only their OR for device registration, never the Friend activity switch.
create table private.notification_group_preferences (
  user_id uuid primary key references public.users(id) on delete cascade,
  reminders_enabled boolean not null default false,
  friend_activity_enabled boolean not null default false,
  revision bigint not null default 0,
  updated_at timestamptz not null default now()
);
create table private.notification_group_requests (
  user_id uuid references public.users(id) on delete cascade,
  request_id uuid not null,
  request_body jsonb not null,
  response jsonb not null,
  created_at timestamptz not null default now(),
  primary key(user_id,request_id)
);
alter table private.notification_group_preferences enable row level security;
alter table private.notification_group_requests enable row level security;
revoke all on private.notification_group_preferences,private.notification_group_requests from public,anon,authenticated;

create function private.notification_group_allowed(p_user uuid,p_group text) returns boolean
language sql stable security definer set search_path='' as $$
  select coalesce((select case p_group when 'reminders' then g.reminders_enabled
    when 'friend_activity' then g.friend_activity_enabled else false end
    from private.notification_group_preferences g where g.user_id=p_user),true)
$$;

create function private.notification_groups_sync_transport(p_user uuid) returns void
language plpgsql security definer set search_path='' as $$
declare g private.notification_group_preferences; begin
  select * into g from private.notification_group_preferences where user_id=p_user;
  if not found then return; end if;
  insert into public.notification_preferences(user_id,push_enabled,friend_posts,tags,
    collaborative_list_invitations,likes,comments,reactions,friend_requests)
  values(p_user,g.reminders_enabled or g.friend_activity_enabled,false,false,false,false,false,false,false)
  on conflict(user_id) do update set push_enabled=excluded.push_enabled,
    friend_posts=case when g.friend_activity_enabled then public.notification_preferences.friend_posts else false end,
    tags=case when g.friend_activity_enabled then public.notification_preferences.tags else false end,
    collaborative_list_invitations=case when g.friend_activity_enabled then public.notification_preferences.collaborative_list_invitations else false end,
    likes=case when g.friend_activity_enabled then public.notification_preferences.likes else false end,
    comments=case when g.friend_activity_enabled then public.notification_preferences.comments else false end,
    reactions=case when g.friend_activity_enabled then public.notification_preferences.reactions else false end,
    friend_requests=case when g.friend_activity_enabled then public.notification_preferences.friend_requests else false end,
    updated_at=now();
end $$;

create function private.notification_groups_ensure(p_user uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  -- Match the delivery transaction lock order before touching group/legacy rows.
  perform private.mugsy_ensure_preferences(p_user);
  perform 1 from private.mugsy_preferences where user_id=p_user for update;
  insert into private.notification_group_preferences(user_id,reminders_enabled,friend_activity_enabled)
  select p_user,
    coalesce(n.push_enabled,false) and (
      coalesce(m.mugsy_enabled and m.consented_at is not null and m.pace<>'off'
        and not m.paused_indefinitely and (m.paused_until is null or m.paused_until<=now()),false)
      or coalesce(r.delivery_activated and (r.reflection_reminders or r.on_this_sip_reminders),false)),
    coalesce(n.push_enabled and (n.friend_posts or n.tags or n.collaborative_list_invitations
      or n.likes or n.comments or n.reactions or n.friend_requests),false)
  from private.mugsy_preferences m
  left join public.notification_preferences n on n.user_id=m.user_id
  left join public.user_reflection_preferences r on r.user_id=m.user_id
  where m.user_id=p_user
  on conflict(user_id) do nothing;
  perform private.notification_groups_sync_transport(p_user);
end $$;

create function private.notification_groups_json(p_user uuid) returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('reminders_enabled',g.reminders_enabled,
    'friend_activity_enabled',g.friend_activity_enabled,
    'any_push_enabled',g.reminders_enabled or g.friend_activity_enabled,
    'revision',g.revision,'delivery_mode',c.mode)
  from private.notification_group_preferences g cross join private.mugsy_delivery_control c
  where g.user_id=p_user and c.singleton
$$;

create function private.notification_groups_cancel_reminders(p_user uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  update private.mugsy_opportunities set status='cancelled',reason='reminders_disabled',claim_token=null
  where user_id=p_user and kind<>'social_digest'
    and (status in ('candidate','reserved','processing','shadow') or (kind='nearby' and status='accepted' and expires_at>now()));
  update private.reflection_reminder_deliveries d set status='cancelled',claim_token=null,
    last_error_code='reminders_disabled',updated_at=now()
  from private.reflection_reminder_occurrences o
  where d.occurrence_id=o.id and o.user_id=p_user and d.status in ('pending','processing');
end $$;
create function private.notification_groups_cancel_friends(p_user uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  update private.activity_push_deliveries d set status='cancelled',claim_token=null,completed_at=now(),
    last_error_code='friend_activity_disabled',updated_at=now()
  from public.activity_events a where d.activity_event_id=a.id and a.recipient_id=p_user and d.status in ('pending','processing');
  update private.mugsy_opportunities set status='cancelled',reason='friend_activity_disabled',claim_token=null
  where user_id=p_user and kind='social_digest' and status in ('candidate','reserved','processing','shadow');
end $$;
create function private.notification_groups_disable_reminders(p_user uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  update private.mugsy_preferences set mugsy_enabled=false,consented_at=null,revision=revision+1,updated_at=now() where user_id=p_user;
  -- Monthly/yearly recap presentation is an in-app choice and is preserved.
  update public.user_reflection_preferences set on_this_sip_reminders=false,reflection_reminders=false,
    delivery_activated=false,delivery_activated_at=null,updated_at=now() where user_id=p_user;
  perform private.notification_groups_cancel_reminders(p_user);
end $$;

-- Older installed clients may narrow a family/category. Reproject only OFF:
-- reading their changes never widens consent for another family or group.
create function private.notification_groups_reconcile_legacy(p_user uuid) returns void
language plpgsql security definer set search_path='' as $$
declare g private.notification_group_preferences; reminders_remain boolean; friends_remain boolean; begin
  select * into g from private.notification_group_preferences where user_id=p_user for update;
  if not found then return; end if;
  reminders_remain:=exists(select 1 from private.mugsy_preferences p where p.user_id=p_user
      and p.mugsy_enabled and p.consented_at is not null and p.pace<>'off'
      and not p.paused_indefinitely and (p.paused_until is null or p.paused_until<=now()))
    or exists(select 1 from public.user_reflection_preferences r where r.user_id=p_user
      and r.delivery_activated and (r.reflection_reminders or r.on_this_sip_reminders));
  friends_remain:=exists(select 1 from public.notification_preferences n where n.user_id=p_user and n.push_enabled
    and (n.friend_posts or n.tags or n.collaborative_list_invitations or n.likes or n.comments or n.reactions or n.friend_requests));
  if (g.reminders_enabled and not reminders_remain) or (g.friend_activity_enabled and not friends_remain) then
    update private.notification_group_preferences set reminders_enabled=g.reminders_enabled and reminders_remain,
      friend_activity_enabled=g.friend_activity_enabled and friends_remain,revision=revision+1,updated_at=now() where user_id=p_user;
    if g.reminders_enabled and not reminders_remain then perform private.notification_groups_disable_reminders(p_user); end if;
    if g.friend_activity_enabled and not friends_remain then perform private.notification_groups_cancel_friends(p_user); end if;
    perform private.notification_groups_sync_transport(p_user);
  end if;
end $$;

create function public.get_notification_groups_v1() returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); begin
  perform private.notification_groups_ensure(actor);
  return private.notification_groups_json(actor);
end $$;

create function public.set_notification_group_v1(p_group text,p_enabled boolean,
  p_expected_revision bigint,p_request_id uuid,p_timezone_name text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); g private.notification_group_preferences;
  prior private.notification_group_requests; body jsonb; response_value jsonb; current_value boolean;
begin
  if p_group is null or p_group not in ('reminders','friend_activity') or p_enabled is null or p_request_id is null
    or not exists(select 1 from pg_catalog.pg_timezone_names where name=p_timezone_name) then
    raise exception 'invalid notification choice' using errcode='22023'; end if;
  perform private.notification_groups_ensure(actor);
  select * into g from private.notification_group_preferences where user_id=actor for update;
  body:=jsonb_build_array(p_group,p_enabled,p_expected_revision,p_timezone_name);
  select * into prior from private.notification_group_requests where user_id=actor and request_id=p_request_id;
  if found then
    if prior.request_body<>body then raise exception 'request identifier reused' using errcode='22023'; end if;
    return prior.response;
  end if;
  if p_expected_revision is distinct from g.revision then
    raise exception 'notification choices changed; reload before saving' using errcode='40001'; end if;
  current_value:=case p_group when 'reminders' then g.reminders_enabled else g.friend_activity_enabled end;
  -- Loading or saving an unchanged value never widens legacy family consent.
  if current_value is distinct from p_enabled then
    if p_group='reminders' then
      update private.notification_group_preferences set reminders_enabled=p_enabled,revision=revision+1,updated_at=now() where user_id=actor;
      if p_enabled then
        update private.mugsy_preferences set mugsy_enabled=true,consented_at=now(),
          experiment_enrolled_at=coalesce(experiment_enrolled_at,now()),timezone_name=p_timezone_name,
          pace=case when pace='off' then 'standard' else pace end,paused_until=null,paused_indefinitely=false,
          revision=revision+1,updated_at=now() where user_id=actor;
        update private.mugsy_attention_state set automatic_pause_until=null,shadow_pause_until=null,
          logging_attempts=0,last_logging_attempt=null,logging_resumed_at=now() where user_id=actor;
        insert into public.user_reflection_preferences(user_id,on_this_sip_reminders,reflection_reminders,
          timezone_name,delivery_activated,delivery_activated_at,client_capability_version,updated_at)
        values(actor,true,true,p_timezone_name,true,now(),1,now())
        on conflict(user_id) do update set on_this_sip_reminders=true,reflection_reminders=true,
          timezone_name=excluded.timezone_name,delivery_activated=true,
          delivery_activated_at=coalesce(public.user_reflection_preferences.delivery_activated_at,now()),
          client_capability_version=greatest(public.user_reflection_preferences.client_capability_version,1),updated_at=now();
        perform private.notification_groups_cancel_reminders(actor);
      else perform private.notification_groups_disable_reminders(actor); end if;
    else
      update private.notification_group_preferences set friend_activity_enabled=p_enabled,revision=revision+1,updated_at=now() where user_id=actor;
      update public.notification_preferences set friend_posts=p_enabled,tags=p_enabled,
        collaborative_list_invitations=p_enabled,likes=p_enabled,comments=p_enabled,reactions=p_enabled,friend_requests=p_enabled,updated_at=now() where user_id=actor;
      if not p_enabled then perform private.notification_groups_cancel_friends(actor); end if;
    end if;
  end if;
  perform private.notification_groups_sync_transport(actor);
  response_value:=private.notification_groups_json(actor);
  insert into private.notification_group_requests values(actor,p_request_id,body,response_value,now());
  delete from private.notification_group_requests where user_id=actor and created_at<now()-interval '90 days';
  return response_value;
end $$;

-- Backfill only existing stored choices. Reads/new accounts start both off;
-- absence of a group row on an older installation retains its legacy contract.
do $$ declare account_id uuid; begin
  for account_id in select user_id from public.notification_preferences
    union select user_id from public.user_reflection_preferences
    union select user_id from private.mugsy_preferences loop
    perform private.notification_groups_ensure(account_id);
  end loop;
end $$;

-- Friend activity has its own gate, including direct Activity and grouped digests.
alter function private.activity_kind_push_enabled(uuid,text) rename to notification_groups_base_activity_kind_push_enabled;
create function private.activity_kind_push_enabled(p_recipient uuid,p_kind text) returns boolean
language sql stable security definer set search_path='' as $$
  select private.notification_group_allowed(p_recipient,'friend_activity')
    and private.notification_groups_base_activity_kind_push_enabled(p_recipient,p_kind)
$$;
revoke all on function private.activity_kind_push_enabled(uuid,text) from public,anon,authenticated,service_role;

-- Legacy settings remain compatible but cannot turn a new group's OFF back on.
-- The old master OFF retains its historical meaning: all remote push is off.
alter function public.set_notification_preferences_v1(boolean,boolean,boolean,boolean,boolean,boolean,boolean,boolean) rename to notification_groups_base_set_activity;
alter function public.notification_groups_base_set_activity(boolean,boolean,boolean,boolean,boolean,boolean,boolean,boolean) set schema private;
create function public.set_notification_preferences_v1(p_push_enabled boolean,p_friend_posts boolean,p_tags boolean,
  p_collaborative_list_invitations boolean,p_likes boolean,p_comments boolean,p_reactions boolean,p_friend_requests boolean)
returns public.notification_preferences language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); g private.notification_group_preferences; result public.notification_preferences;
begin
  perform private.mugsy_ensure_preferences(actor);
  perform 1 from private.mugsy_preferences where user_id=actor for update;
  select * into g from private.notification_group_preferences where user_id=actor for update;
  if not found then return private.notification_groups_base_set_activity(p_push_enabled,p_friend_posts,p_tags,p_collaborative_list_invitations,p_likes,p_comments,p_reactions,p_friend_requests); end if;
  if not p_push_enabled then
    update private.notification_group_preferences set reminders_enabled=false,friend_activity_enabled=false,revision=revision+1,updated_at=now() where user_id=actor;
    perform private.notification_groups_disable_reminders(actor);
    perform private.notification_groups_cancel_friends(actor);
    g.reminders_enabled:=false; g.friend_activity_enabled:=false;
  end if;
  result:=private.notification_groups_base_set_activity(g.reminders_enabled or g.friend_activity_enabled,
    p_friend_posts and g.friend_activity_enabled,p_tags and g.friend_activity_enabled,
    p_collaborative_list_invitations and g.friend_activity_enabled,p_likes and g.friend_activity_enabled,
    p_comments and g.friend_activity_enabled,p_reactions and g.friend_activity_enabled,p_friend_requests and g.friend_activity_enabled);
  perform private.notification_groups_reconcile_legacy(actor);
  perform private.notification_groups_sync_transport(actor);
  select * into result from public.notification_preferences where user_id=actor;
  return result;
end $$;

alter function public.set_reflection_preferences(boolean,boolean,boolean,boolean) rename to notification_groups_base_set_reflection;
alter function public.notification_groups_base_set_reflection(boolean,boolean,boolean,boolean) set schema private;
create function public.set_reflection_preferences(p_monthly_recaps boolean,p_yearly_recaps boolean,p_on_this_sip_reminders boolean,p_reflection_reminders boolean)
returns public.user_reflection_preferences language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); enabled boolean; result public.user_reflection_preferences; begin
  perform private.mugsy_ensure_preferences(actor); perform 1 from private.mugsy_preferences where user_id=actor for update;
  enabled:=private.notification_group_allowed(actor,'reminders');
  result:=private.notification_groups_base_set_reflection(p_monthly_recaps,p_yearly_recaps,p_on_this_sip_reminders and enabled,p_reflection_reminders and enabled);
  perform private.notification_groups_reconcile_legacy(actor);
  select * into result from public.user_reflection_preferences where user_id=actor;
  return result;
end $$;
alter function public.set_reflection_preferences_v2(boolean,boolean,boolean,boolean,text,boolean,integer) rename to notification_groups_base_set_reflection_v2;
alter function public.notification_groups_base_set_reflection_v2(boolean,boolean,boolean,boolean,text,boolean,integer) set schema private;
create function public.set_reflection_preferences_v2(p_monthly_recaps boolean,p_yearly_recaps boolean,p_on_this_sip_reminders boolean,p_reflection_reminders boolean,p_timezone_name text,p_delivery_activated boolean,p_client_capability_version integer)
returns public.user_reflection_preferences language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); enabled boolean; result public.user_reflection_preferences; begin
  perform private.mugsy_ensure_preferences(actor); perform 1 from private.mugsy_preferences where user_id=actor for update;
  enabled:=private.notification_group_allowed(actor,'reminders');
  result:=private.notification_groups_base_set_reflection_v2(p_monthly_recaps,p_yearly_recaps,p_on_this_sip_reminders and enabled,p_reflection_reminders and enabled,p_timezone_name,p_delivery_activated and enabled,p_client_capability_version);
  perform private.notification_groups_reconcile_legacy(actor);
  select * into result from public.user_reflection_preferences where user_id=actor;
  return result;
end $$;
alter function public.set_mugsy_preferences_v1(boolean,text,integer,integer,integer,text,timestamptz,boolean,bigint,uuid) rename to notification_groups_base_set_mugsy;
alter function public.notification_groups_base_set_mugsy(boolean,text,integer,integer,integer,text,timestamptz,boolean,bigint,uuid) set schema private;
create function public.set_mugsy_preferences_v1(p_mugsy_enabled boolean,p_pace text,p_preferred_minute integer,p_window_start_minute integer,p_window_end_minute integer,p_timezone_name text,p_paused_until timestamptz,p_paused_indefinitely boolean,p_expected_revision bigint,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); already_applied boolean; result jsonb; begin
  perform private.mugsy_ensure_preferences(actor); perform 1 from private.mugsy_preferences where user_id=actor for update;
  select exists(select 1 from private.mugsy_preference_requests where user_id=actor and request_id=p_request_id) into already_applied;
  result:=private.notification_groups_base_set_mugsy(p_mugsy_enabled and private.notification_group_allowed(actor,'reminders'),p_pace,p_preferred_minute,p_window_start_minute,p_window_end_minute,p_timezone_name,p_paused_until,p_paused_indefinitely,p_expected_revision,p_request_id);
  if not already_applied then
    perform private.notification_groups_reconcile_legacy(actor);
    result:=private.mugsy_preferences_json(actor);
    update private.mugsy_preference_requests set response=result where user_id=actor and request_id=p_request_id;
  end if;
  return result;
end $$;

-- Legacy reflection workers retain their RPC name and fenced cancellation.
alter function public.revalidate_reflection_reminder_delivery_v1(uuid,uuid,bigint) rename to notification_groups_base_reflection_revalidation;
alter function public.notification_groups_base_reflection_revalidation(uuid,uuid,bigint) set schema private;
create function public.revalidate_reflection_reminder_delivery_v1(p_delivery_id uuid,p_claim_token uuid,p_lease_version bigint)
returns jsonb language plpgsql security definer set search_path='' as $$
declare owner_id uuid; begin
  perform private.mugsy_require_service();
  select o.user_id into owner_id from private.reflection_reminder_deliveries d
    join private.reflection_reminder_occurrences o on o.id=d.occurrence_id
    where d.id=p_delivery_id and d.claim_token=p_claim_token and d.lease_version=p_lease_version and d.status='processing';
  if owner_id is not null and not private.notification_group_allowed(owner_id,'reminders') then
    update private.reflection_reminder_deliveries set status='cancelled',claim_token=null,last_error_code='reminders_disabled',updated_at=now()
      where id=p_delivery_id and claim_token=p_claim_token and lease_version=p_lease_version and status='processing';
    return jsonb_build_object('eligible',false);
  end if;
  return private.notification_groups_base_reflection_revalidation(p_delivery_id,p_claim_token,p_lease_version);
end $$;

-- Shared attention rules remain automatic; a hidden legacy reminder pause
-- cannot disable independently enabled Friend activity digests.
create or replace function private.mugsy_suppression_reason(p_user uuid,p_kind text,p_now timestamptz,p_existing uuid default null)
returns text language plpgsql security definer set search_path='' as $$
declare p private.mugsy_preferences; s private.mugsy_attention_state; c private.mugsy_delivery_control;
  local_now timestamp; minute integer; recent_count integer; last_save timestamptz; attempts integer; last_attempt timestamptz;
begin
  select * into p from private.mugsy_preferences where user_id=p_user for update;
  if not found then return 'preferences_missing'; end if;
  select * into c from private.mugsy_delivery_control where singleton;
  select * into s from private.mugsy_attention_state where user_id=p_user;
  if not private.is_live_account_as(p_user) or not private.activity_recipient_is_eligible_v2(p_user)
    or exists(select 1 from private.moderation_actions a where a.subject_kind='user' and a.subject_id=p_user
      and a.action_kind='account_suspended' and a.revoked_at is null and a.starts_at<=clock_timestamp()+interval '30 seconds'
      and (a.ends_at is null or a.ends_at>clock_timestamp())) then return 'account_unavailable'; end if;
  if not private.notification_group_allowed(p_user,case when p_kind='social_digest' then 'friend_activity' else 'reminders' end) then
    return case when p_kind='social_digest' then 'friend_activity_disabled' else 'reminders_disabled' end;
  end if;
  if not exists(select 1 from public.notification_preferences n where n.user_id=p_user and n.push_enabled) then return 'master_off'; end if;
  if ((p.pace='off' or p.paused_indefinitely or p.paused_until>p_now)
    and (p_kind<>'social_digest' or not exists(select 1 from private.notification_group_preferences where user_id=p_user)))
    or (c.mode='shadow' and s.shadow_pause_until>p_now) or (c.mode<>'shadow' and s.automatic_pause_until>p_now) then return 'paused'; end if;
  if p.timezone_name is null or not exists(select 1 from pg_catalog.pg_timezone_names where name=p.timezone_name) then return 'timezone_missing'; end if;
  if p_kind=any(c.disabled_kinds) then return 'category_disabled'; end if;
  if c.circuit_until>p_now then return 'circuit_open'; end if;
  if private.mugsy_primary_device(p_user) is null then return 'capability_missing'; end if;
  if private.mugsy_has_legacy_device(p_user) then return 'legacy_installation'; end if;
  if s.active_until>p_now or s.composing_until>p_now or exists(select 1 from public.user_devices d where d.user_id=p_user and d.disabled_at is null and (d.mugsy_active_until>p_now or d.mugsy_composing_until>p_now)) then return 'currently_active'; end if;
  local_now:=p_now at time zone p.timezone_name;
  minute:=extract(hour from local_now)::integer*60+extract(minute from local_now)::integer;
  if minute<p.window_start_minute or minute>=p.window_end_minute then return 'quiet_hours'; end if;
  if exists(select 1 from private.mugsy_direct_receipts d where d.user_id=p_user and d.created_at>p_now-interval '12 hours') then return 'recent_direct_activity'; end if;
  if exists(select 1 from private.mugsy_attention_ledger l where l.shadow=(c.mode='shadow') and l.user_id=p_user and l.opportunity_id is distinct from p_existing
    and l.charged_at>p_now-interval '48 hours') then return 'spacing'; end if;
  if exists(select 1 from private.mugsy_attention_ledger l where l.shadow=(c.mode='shadow') and l.user_id=p_user and l.opportunity_id is distinct from p_existing
    and (l.charged_at at time zone p.timezone_name)::date=local_now::date) then return 'local_day_limit'; end if;
  select count(*) into recent_count from private.mugsy_attention_ledger l where l.shadow=(c.mode='shadow') and l.user_id=p_user
    and l.opportunity_id is distinct from p_existing and l.charged_at>p_now-interval '168 hours';
  if recent_count>=(case when p.pace='light' then 1 else 3 end) then return 'weekly_budget'; end if;
  if p_kind in ('first_memory','second_memory','return_memory','home_memory','repeat_memory','photo_memory','nearby') then
    select max(m.completed_at) into last_save from private.mugsy_completed_memories(p_user) m;
    if last_save>p_now-interval '48 hours' then return 'recent_completion'; end if;
    select count(*) into recent_count from private.mugsy_attention_ledger l where l.shadow=(c.mode='shadow') and l.user_id=p_user
      and l.opportunity_id is distinct from p_existing and l.charged_at>p_now-interval '168 hours'
      and l.kind in ('first_memory','second_memory','return_memory','home_memory','repeat_memory','photo_memory','nearby');
    if recent_count>=2 then return 'logging_budget'; end if;
    if p_kind<>'nearby' then
      if not p.mugsy_enabled or p.consented_at is null then return 'engagement_consent_missing'; end if;
      if exists(select 1 from public.user_devices d where d.user_id=p_user and d.disabled_at is null and d.last_seen_at>p_now-interval '30 days' and d.mugsy_capability_version>=1 and not d.mugsy_baseline_ready) then return 'completion_baseline_missing'; end if;
      if p.holdout then return 'holdout'; end if;
      if c.mode='shadow' then
        select count(*),max(l.charged_at) into attempts,last_attempt from private.mugsy_attention_ledger l
          where l.shadow and l.user_id=p_user and l.opportunity_id is distinct from p_existing
            and l.kind in ('first_memory','second_memory','return_memory','home_memory','repeat_memory','photo_memory')
            and l.charged_at>coalesce(last_save,p.created_at);
      elsif last_save is distinct from s.logging_episode_at then
        update private.mugsy_attention_state set logging_episode_at=last_save,logging_attempts=0,last_logging_attempt=null where user_id=p_user;
        attempts:=0; last_attempt:=null;
      else attempts:=s.logging_attempts; last_attempt:=s.last_logging_attempt; end if;
      if p_existing is not null and exists(select 1 from private.mugsy_attention_ledger where opportunity_id=p_existing) then
        attempts:=greatest(attempts-1,0);
        select max(l.charged_at) into last_attempt from private.mugsy_attention_ledger l
          where l.shadow=(c.mode='shadow') and l.user_id=p_user and l.opportunity_id<>p_existing
            and l.kind in ('first_memory','second_memory','return_memory','home_memory','repeat_memory','photo_memory')
            and l.charged_at>coalesce(last_save,s.logging_resumed_at,p.created_at);
      end if;
      if p_kind='first_memory' and attempts>=1 then return 'first_memory_sunset'; end if;
      if attempts>=2 then return 'logging_sunset'; end if;
      if last_attempt>p_now-interval '7 days' then return 'logging_cooldown'; end if;
    end if;
  end if;
  select count(*) into recent_count from private.mugsy_attention_ledger l
    join private.mugsy_opportunities o on o.id=l.opportunity_id
    where l.shadow=(c.mode='shadow') and l.user_id=p_user and l.charged_at>p_now-interval '21 days'
      and l.opportunity_id is distinct from p_existing
      and l.outcome in ('accepted','unknown') and o.opened_at is null
      and l.charged_at>coalesce(s.last_return_at,'-infinity'::timestamptz)
      and l.charged_at>coalesce((select max(completed_at) from private.mugsy_completed_memories(p_user)),'-infinity'::timestamptz);
  if recent_count>=3 then
    if c.mode='shadow' then update private.mugsy_attention_state set shadow_pause_until=p_now+interval '30 days' where user_id=p_user;
    else update private.mugsy_attention_state set automatic_pause_until=p_now+interval '30 days' where user_id=p_user; end if;
    return 'automatic_pause';
  end if;
  return null;
end $$;

-- Explicit grants for the owner facade and unchanged worker signatures. Private
-- base functions cannot be called through an exposed privileged escape hatch.
do $$ declare f record; begin
  for f in select p.oid::regprocedure signature,n.nspname schema_name,p.proname name
    from pg_catalog.pg_proc p join pg_catalog.pg_namespace n on n.oid=p.pronamespace
    where (n.nspname='private' and p.proname like 'notification_group%')
      or (n.nspname='public' and p.proname in ('get_notification_groups_v1','set_notification_group_v1',
        'set_notification_preferences_v1','set_reflection_preferences','set_reflection_preferences_v2','set_mugsy_preferences_v1',
        'revalidate_reflection_reminder_delivery_v1')) loop
    execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
    if f.schema_name='public' then
      if f.name='revalidate_reflection_reminder_delivery_v1' then
        execute format('grant execute on function %s to service_role',f.signature);
      else execute format('grant execute on function %s to authenticated',f.signature); end if;
    end if;
  end loop;
end $$;
comment on table private.notification_group_preferences is 'Independent explicit Reminders and Friend activity choices. Registration uses their OR; category consent stays separate.';
comment on function public.set_notification_group_v1(text,boolean,bigint,uuid,text) is 'Owner-bound targeted group mutation with independent revision and idempotency. The sibling group never grants implicit consent.';
commit;
