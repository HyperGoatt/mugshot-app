begin;

-- Activity remains the badge authority. Reminder history has owner-bound read
-- receipts of its own; reading it never invents a push receipt or route open.
create table private.activity_inbox_reads (
  user_id uuid references public.users(id) on delete cascade,
  inbox_key text not null check(length(inbox_key) between 1 and 240),
  read_at timestamptz not null default now(),
  primary key(user_id,inbox_key)
);
create table private.activity_inbox_nearby_receipts (
  permit_id uuid primary key references private.mugsy_opportunities(id) on delete cascade,
  user_id uuid not null references public.users(id) on delete cascade,
  device_record_id uuid references public.user_devices(id) on delete set null,
  enqueued_at timestamptz not null default now()
);
create index activity_inbox_nearby_owner_idx on private.activity_inbox_nearby_receipts(user_id,enqueued_at desc);
-- A reviewed snapshot of the canonical copy registry, checked against that
-- registry by the disposable SQL contracts. No generated or personal copy.
create table private.activity_inbox_template_copy (
  id text primary key,
  family text not null,
  title text not null,
  body text not null
);
alter table private.activity_inbox_reads enable row level security;
alter table private.activity_inbox_nearby_receipts enable row level security;
alter table private.activity_inbox_template_copy enable row level security;
revoke all on private.activity_inbox_reads,private.activity_inbox_nearby_receipts,
  private.activity_inbox_template_copy from public,anon,authenticated;

insert into private.activity_inbox_template_copy(id,family,title,body)
select id,family,title,body from jsonb_to_recordset($copy$[
  {
    "id": "first_memory_1",
    "family": "first_memory",
    "title": "A tiny introduction",
    "body": "One drink. One little memory. Your journal starts with you."
  },
  {
    "id": "first_memory_2",
    "family": "first_memory",
    "title": "Small start, good story",
    "body": "Had a drink worth remembering? Your first Mugshot can start there."
  },
  {
    "id": "first_memory_3",
    "family": "first_memory",
    "title": "Room for your first sip",
    "body": "A little photo, a little note, a memory to come back to."
  },
  {
    "id": "first_memory_4",
    "family": "first_memory",
    "title": "Every journal starts somewhere",
    "body": "Keep one drink memory when the moment feels right."
  },
  {
    "id": "second_memory_1",
    "family": "second_memory",
    "title": "The sequel could be good",
    "body": "Had a sip worth keeping? There’s room for the next chapter."
  },
  {
    "id": "second_memory_2",
    "family": "second_memory",
    "title": "A journal with a little company",
    "body": "One memory is a lovely start. Keep the next one when it finds you."
  },
  {
    "id": "second_memory_3",
    "family": "second_memory",
    "title": "Another little chapter",
    "body": "Had a drink you’d like to remember? Your journal has room."
  },
  {
    "id": "second_memory_4",
    "family": "second_memory",
    "title": "Mugsy left the page open",
    "body": "The next drink memory can be as simple as a photo and a thought."
  },
  {
    "id": "photo_memory_1",
    "family": "photo_memory",
    "title": "Camera ready, Mugsy ready",
    "body": "A drink worth remembering deserves a little place in your journal."
  },
  {
    "id": "photo_memory_2",
    "family": "photo_memory",
    "title": "A little frame of reference",
    "body": "Had a sip worth a photo? Keep the moment in your Mugshots."
  },
  {
    "id": "photo_memory_3",
    "family": "photo_memory",
    "title": "Good memories can be photogenic",
    "body": "A photo can be the start of your next drink memory."
  },
  {
    "id": "photo_memory_4",
    "family": "photo_memory",
    "title": "Picture a little keepsake",
    "body": "Keep a photo of a drink you’d like to remember, whenever you’re ready."
  },
  {
    "id": "repeat_memory_1",
    "family": "repeat_memory",
    "title": "The usual has range",
    "body": "Keep the familiar bits. Remember what made this one different."
  },
  {
    "id": "repeat_memory_2",
    "family": "repeat_memory",
    "title": "Same order, new chapter",
    "body": "Revisit a familiar drink and keep a fresh memory of this one."
  },
  {
    "id": "repeat_memory_3",
    "family": "repeat_memory",
    "title": "A familiar face in your journal",
    "body": "Your next memory can start with an order you already know."
  },
  {
    "id": "repeat_memory_4",
    "family": "repeat_memory",
    "title": "Your usual, with a little context",
    "body": "Had your familiar favorite again? There’s room for a fresh note."
  },
  {
    "id": "home_memory_1",
    "family": "home_memory",
    "title": "Small tweaks, good notes",
    "body": "Your next little discovery has a place in your Home journal."
  },
  {
    "id": "home_memory_2",
    "family": "home_memory",
    "title": "A note for the next make",
    "body": "Keep what you learn from a drink you made at home."
  },
  {
    "id": "home_memory_3",
    "family": "home_memory",
    "title": "A little kitchen curiosity",
    "body": "Had a home make worth remembering? Keep the details for yourself."
  },
  {
    "id": "home_memory_4",
    "family": "home_memory",
    "title": "Mugsy brought the notebook",
    "body": "A small note from your next home make can be a useful little keepsake."
  },
  {
    "id": "weekly_pour_1",
    "family": "weekly_pour",
    "title": "Your week, freshly brewed",
    "body": "Mugsy gathered the moments you kept. Your Weekly Pour is ready."
  },
  {
    "id": "weekly_pour_2",
    "family": "weekly_pour",
    "title": "A little week in a little story",
    "body": "The moments you kept have a Weekly Pour to call their own."
  },
  {
    "id": "weekly_pour_3",
    "family": "weekly_pour",
    "title": "Your memories have a cover story",
    "body": "Your Weekly Pour brings this week’s saved moments together."
  },
  {
    "id": "weekly_pour_4",
    "family": "weekly_pour",
    "title": "A few moments worth revisiting",
    "body": "Your Weekly Pour is ready whenever you’d like a look back."
  },
  {
    "id": "return_memory_1",
    "family": "return_memory",
    "title": "Mugsy saved you a seat",
    "body": "Start with one little memory. There’s no catching up to do."
  },
  {
    "id": "return_memory_2",
    "family": "return_memory",
    "title": "Your journal travels at your pace",
    "body": "Had a sip worth keeping? Pick up with one small memory."
  },
  {
    "id": "return_memory_3",
    "family": "return_memory",
    "title": "A fresh page, whenever you like",
    "body": "Your next drink memory can be a little moment of its own."
  },
  {
    "id": "return_memory_4",
    "family": "return_memory",
    "title": "A little hello from Mugsy",
    "body": "There’s room for a new memory whenever one comes your way."
  },
  {
    "id": "on_this_day_1",
    "family": "on_this_day",
    "title": "A little time travel",
    "body": "A memory from this day is waiting in your journal."
  },
  {
    "id": "on_this_day_2",
    "family": "on_this_day",
    "title": "A familiar date, a little memory",
    "body": "There’s a saved moment from this day to revisit."
  },
  {
    "id": "on_this_day_3",
    "family": "on_this_day",
    "title": "Your journal kept this one",
    "body": "A memory from this day has come around again."
  },
  {
    "id": "on_this_day_4",
    "family": "on_this_day",
    "title": "A small look back",
    "body": "Mugsy found a memory from this day in your journal."
  }
]$copy$::jsonb) as t(id text,family text,title text,body text);

create function private.activity_inbox_reminders_v1(p_user uuid)
returns table(event_id uuid,inbox_key text,source text,family text,title text,body text,
  deep_link text,week_end timestamptz,memory_id uuid,created_at timestamptz,
  route_expires_at timestamptz,template_id text)
language sql stable security definer set search_path='' as $$
  with candidates as (
    select o.id as event_id,
      case o.kind
        when 'weekly_pour' then 'weekly:'||to_char(o.week_end at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
        when 'on_this_day' then 'anniversary:'||o.target_visit_id::text||':'||coalesce(
          substring(o.opportunity_key from '^anniversary:([0-9]{4}-[0-9]{2}-[0-9]{2})$'),
          (o.scheduled_at at time zone 'UTC')::date::text)
        else 'mugsy:'||o.id::text end as inbox_key,
      'mugsy'::text as source,o.kind as family,c.title,c.body,
      case o.kind
        when 'weekly_pour' then 'mugshot://mugsy/weekly?end='||to_char(o.week_end at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
        when 'on_this_day' then 'mugshot://mugsy/memory/'||o.target_visit_id::text
        when 'home_memory' then 'mugshot://mugsy/home'
        when 'repeat_memory' then 'mugshot://mugsy/repeat'
        else 'mugshot://mugsy/log' end as deep_link,
      o.week_end,o.target_visit_id as memory_id,
      coalesce(o.completed_at,o.dispatch_started_at) as created_at,
      o.created_at+interval '90 days' as route_expires_at,o.template_id,1 as preference
    from private.mugsy_opportunities o
    join private.mugsy_attention_ledger l on l.opportunity_id=o.id and l.user_id=o.user_id
      and not l.shadow and l.outcome='accepted'
    join private.activity_inbox_template_copy c on c.id=o.template_id and c.family=o.kind
    where o.user_id=p_user and o.status='accepted' and o.dispatch_started_at is not null
      and o.kind not in ('social_digest','nearby') and o.created_at+interval '90 days'>now()
      and (o.kind<>'weekly_pour' or (o.week_end is not null and exists(
        select 1 from private.mugsy_completed_memories(p_user) m
        where m.memory_at>=o.week_end-interval '168 hours' and m.memory_at<o.week_end)))
      and (o.kind<>'on_this_day' or exists(select 1 from public.visits v
        where v.id=o.target_visit_id and v.user_id=p_user and v.upload_state='complete'
          and private.can_view_visit_as(v.id,p_user)))
    union all
    select o.id,
      case o.reminder_kind when 'weekly_reflection' then 'weekly:'||to_char(o.scheduled_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
        else 'anniversary:'||o.target_visit_id::text||':'||o.local_occurrence_date::text end,
      'reflection',case o.reminder_kind when 'weekly_reflection' then 'weekly_pour' else 'on_this_day' end,
      c.title,c.body,
      case o.reminder_kind when 'weekly_reflection' then 'mugshot://mugsy/weekly?end='||to_char(o.scheduled_at at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"')
        else 'mugshot://mugsy/memory/'||o.target_visit_id::text end,
      case when o.reminder_kind='weekly_reflection' then o.scheduled_at end,
      o.target_visit_id,coalesce(delivered.sent_at,o.scheduled_at),o.created_at+interval '90 days',null,2
    from private.reflection_reminder_occurrences o
    join lateral (select min(d.completed_at) as sent_at from private.reflection_reminder_deliveries d
      where d.occurrence_id=o.id and d.status='sent' having count(*)>0) delivered on true
    join private.activity_inbox_template_copy c on c.id=case o.reminder_kind
      when 'weekly_reflection' then 'weekly_pour_1' else 'on_this_day_1' end
    where o.user_id=p_user and o.created_at+interval '90 days'>now()
      and (o.reminder_kind<>'weekly_reflection' or exists(
        select 1 from private.mugsy_completed_memories(p_user) m
        where m.memory_at>=o.scheduled_at-interval '168 hours' and m.memory_at<o.scheduled_at))
      and (o.reminder_kind<>'on_this_day' or exists(select 1 from public.visits v
        where v.id=o.target_visit_id and v.user_id=p_user and v.upload_state='complete'
          and private.can_view_visit_as(v.id,p_user)))
    union all
    -- A permit charge alone does not establish that a local notification was
    -- scheduled. Only the authenticated post-enqueue acknowledgement adds it.
    select o.id,'nearby:'||o.id::text,'nearby','nearby','A little discovery nearby',
      'Open the Map to find a place for your next drink memory.',
      'mugshot://mugsy/journal',null,null,r.enqueued_at,o.created_at+interval '90 days',null,3
    from private.activity_inbox_nearby_receipts r
    join private.mugsy_opportunities o on o.id=r.permit_id and o.user_id=r.user_id and o.kind='nearby'
    join private.mugsy_attention_ledger l on l.opportunity_id=o.id and l.user_id=o.user_id
      and not l.shadow and l.outcome='accepted'
    where r.user_id=p_user and o.created_at+interval '90 days'>now()
  )
  select distinct on (c.inbox_key) c.event_id,c.inbox_key,c.source,c.family,c.title,c.body,
    c.deep_link,c.week_end,c.memory_id,c.created_at,c.route_expires_at,c.template_id
  from candidates c
  order by c.inbox_key,c.preference,c.created_at desc,c.event_id desc
$$;

create function private.activity_inbox_metadata_v1(p_user uuid,p_row jsonb)
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('source',p_row->'source','occurrence_id',p_row->'event_id',
    'recipient_id',p_user,'deep_link',p_row->'deep_link','expires_at',p_row->'route_expires_at',
    'family',p_row->'family','week_end',p_row->'week_end','memory_id',p_row->'memory_id',
    'inbox_key',p_row->'inbox_key','template_id',p_row->'template_id')
$$;

create function public.list_activity_inbox_v1(p_limit integer default 30,
  p_before_created_at timestamptz default null,p_before_id uuid default null,
  p_before_inbox_key text default null)
returns table(event_id uuid,kind text,actor_user_id uuid,actor_display_name text,
  actor_username text,actor_avatar_url text,title text,body text,visit_id uuid,
  comment_id uuid,cafe_list_id uuid,friend_request_id uuid,deep_link text,
  can_open_visit boolean,can_remove_tag boolean,created_at timestamptz,read_at timestamptz,
  inbox_key text,reminder_metadata jsonb)
language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); begin
  return query
  with combined as (
    select e.id as event_id,e.kind,e.actor_user_id,u.display_name as actor_display_name,
      u.username as actor_username,u.avatar_url as actor_avatar_url,
      private.activity_display_copy_v1(e)->>'title' as title,
      case when e.kind='tag' and not private.can_view_visit_as(e.visit_id,actor)
        then left(coalesce(nullif(btrim(u.display_name),''),'@'||u.username)||' tagged you in a MugShot you can''t view.',280)
        else private.activity_display_copy_v1(e)->>'body' end as body,
      e.visit_id,e.comment_id,e.cafe_list_id,e.friend_request_id,
      case when e.kind='tag' and not private.can_view_visit_as(e.visit_id,actor)
        then 'mugshot://activity' else e.deep_link end as deep_link,
      private.can_view_visit_as(e.visit_id,actor) as can_open_visit,
      e.kind='tag' and exists(select 1 from public.visit_companions t
        where t.visit_id=e.visit_id and t.companion_user_id=actor and t.added_by=e.actor_user_id) as can_remove_tag,
      e.created_at,e.read_at,'activity:'||e.id::text as inbox_key,null::jsonb as reminder_metadata
    from public.activity_events e join public.users u on u.id=e.actor_user_id
    where e.recipient_id=actor and private.activity_event_is_visible(e,actor)
    union all
    select r.event_id,'mugsy_reminder',null,'Mugsy','mugsy',null,r.title,r.body,r.memory_id,
      null,null,null,r.deep_link,false,false,r.created_at,receipt.read_at,r.inbox_key,
      private.activity_inbox_metadata_v1(actor,to_jsonb(r))
    from private.activity_inbox_reminders_v1(actor) r
    left join private.activity_inbox_reads receipt on receipt.user_id=actor and receipt.inbox_key=r.inbox_key
  )
  select c.* from combined c
  where p_before_created_at is null or c.created_at<p_before_created_at
    or (c.created_at=p_before_created_at and (p_before_id is null or c.event_id<p_before_id
      or (c.event_id=p_before_id and p_before_inbox_key is not null and c.inbox_key<p_before_inbox_key)))
  order by c.created_at desc,c.event_id desc,c.inbox_key desc
  limit least(greatest(coalesce(p_limit,30),1),50);
end $$;

create function public.get_activity_inbox_unread_v1() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); social_count integer; reminder_count integer; begin
  social_count:=public.activity_unread_count_v1();
  select count(*)::integer into reminder_count from private.activity_inbox_reminders_v1(actor) r
    where not exists(select 1 from private.activity_inbox_reads read
      where read.user_id=actor and read.inbox_key=r.inbox_key);
  return jsonb_build_object('unread_total',social_count+reminder_count,'social_unread_count',social_count);
end $$;

create function public.mark_activity_inbox_read_v1(p_inbox_key text default null) returns integer
language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); begin
  if p_inbox_key is not null and length(p_inbox_key)>240 then raise exception 'invalid inbox key' using errcode='22023'; end if;
  perform private.mugsy_ensure_preferences(actor);
  perform 1 from private.mugsy_preferences where user_id=actor for update;
  update public.activity_events e set read_at=coalesce(e.read_at,now())
    where e.recipient_id=actor and e.read_at is null
      and (p_inbox_key is null or 'activity:'||e.id::text=p_inbox_key)
      and private.activity_event_is_visible(e,actor);
  insert into private.activity_inbox_reads(user_id,inbox_key)
    select actor,r.inbox_key from private.activity_inbox_reminders_v1(actor) r
    where p_inbox_key is null or r.inbox_key=p_inbox_key
    on conflict(user_id,inbox_key) do nothing;
  delete from private.activity_inbox_reads where user_id=actor and read_at<now()-interval '90 days';
  -- Legacy mark_activity_read_v1 deliberately keeps its rows-updated contract.
  -- This version returns the authoritative remaining badge count instead.
  return public.activity_unread_count_v1();
end $$;

create function public.get_activity_inbox_destination_v1(p_inbox_key text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); result jsonb; begin
  select private.activity_inbox_metadata_v1(actor,to_jsonb(r)) into result
    from private.activity_inbox_reminders_v1(actor) r where r.inbox_key=p_inbox_key;
  return result;
end $$;

create function public.record_activity_inbox_nearby_v1(p_permit_id uuid,p_device_id uuid,
  p_enqueued_at timestamptz default null) returns boolean
language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); o private.mugsy_opportunities; device uuid;
  p private.mugsy_preferences; c private.mugsy_delivery_control; s private.mugsy_attention_state;
  enqueued timestamptz:=coalesce(p_enqueued_at,now()); begin
  perform private.mugsy_ensure_preferences(actor);
  select * into p from private.mugsy_preferences where user_id=actor for update;
  select * into c from private.mugsy_delivery_control where singleton;
  select * into s from private.mugsy_attention_state where user_id=actor;
  select * into o from private.mugsy_opportunities where id=p_permit_id and user_id=actor and kind='nearby';
  if not found then return false; end if;
  select d.id into device from public.user_devices d where d.user_id=actor and d.device_id=p_device_id and d.id=o.device_record_id;
  if device is null then return false; end if;
  if exists(select 1 from private.activity_inbox_nearby_receipts r where r.permit_id=o.id and r.user_id=actor and r.device_record_id=device) then return true; end if;
  -- This acknowledges an OS enqueue that already happened. Its original time
  -- must fit the original permit; it never extends that permit or sends again.
  -- Modest clock skew is allowed, while arbitrary future/backdated claims and
  -- receipts beyond the existing 90-day routing retention are rejected.
  if not isfinite(enqueued) or enqueued<o.scheduled_at or enqueued>=o.expires_at
    or enqueued>now()+interval '30 seconds' or enqueued<now()-interval '90 days'
    or o.created_at+interval '90 days'<=now() then return false; end if;
  -- Current authorization still wins. Replaying historical acknowledgement is
  -- not a new interruption: do not rerun quiet hours, foreground suppression,
  -- later completion or later budget use after the OS accepted the request.
  if o.status<>'accepted' or not private.mugsy_is_coordinated(actor)
    or device is distinct from private.mugsy_primary_device(actor)
    or o.preference_revision<>p.revision
    or not private.activity_recipient_is_eligible_v2(actor)
    or exists(select 1 from private.moderation_actions a where a.subject_kind='user' and a.subject_id=actor
      and a.action_kind='account_suspended' and a.revoked_at is null and a.starts_at<=clock_timestamp()+interval '30 seconds'
      and (a.ends_at is null or a.ends_at>clock_timestamp()))
    or not private.notification_group_allowed(actor,'reminders')
    or not exists(select 1 from public.notification_preferences n where n.user_id=actor and n.push_enabled)
    or p.pace='off' or p.paused_indefinitely or p.paused_until>now() or s.automatic_pause_until>now()
    or p.timezone_name is null or not exists(select 1 from pg_catalog.pg_timezone_names where name=p.timezone_name)
    or 'nearby'=any(c.disabled_kinds) or c.circuit_until>now()
    or not exists(select 1 from private.mugsy_attention_ledger l where l.opportunity_id=o.id and l.user_id=actor and not l.shadow and l.outcome='accepted')
    then return false; end if;
  insert into private.activity_inbox_nearby_receipts(permit_id,user_id,device_record_id,enqueued_at)
    values(o.id,actor,device,enqueued) on conflict(permit_id) do nothing;
  return true;
end $$;

-- Existing native privacy export already fetches this owner-bound projection.
alter function public.get_mugsy_owner_data_v1() rename to activity_inbox_base_owner_data;
alter function public.activity_inbox_base_owner_data() set schema private;
revoke all on function private.activity_inbox_base_owner_data() from public,anon,authenticated,service_role;
create function public.get_mugsy_owner_data_v1() returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.mugsy_require_actor(); begin
  return private.activity_inbox_base_owner_data()||jsonb_build_object(
    'activity_inbox_reads',coalesce((select jsonb_agg(jsonb_build_object('inbox_key',r.inbox_key,'read_at',r.read_at))
      from private.activity_inbox_reads r where r.user_id=actor),'[]'::jsonb),
    'nearby_enqueued_receipts',coalesce((select jsonb_agg(jsonb_build_object('permit_id',r.permit_id,'enqueued_at',r.enqueued_at))
      from private.activity_inbox_nearby_receipts r where r.user_id=actor),'[]'::jsonb));
end $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure as signature,n.nspname as namespace from pg_proc p
    join pg_namespace n on n.oid=p.pronamespace where
    (n.nspname='private' and p.proname in ('activity_inbox_reminders_v1','activity_inbox_metadata_v1'))
    or (n.nspname='public' and p.proname in ('list_activity_inbox_v1','get_activity_inbox_unread_v1',
      'mark_activity_inbox_read_v1','get_activity_inbox_destination_v1','record_activity_inbox_nearby_v1','get_mugsy_owner_data_v1')) loop
    execute format('revoke all on function %s from public,anon,authenticated,service_role',f.signature);
    if f.namespace='public' then execute format('grant execute on function %s to authenticated',f.signature); end if;
  end loop;
end $$;
notify pgrst,'reload schema';
commit;
