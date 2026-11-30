-- Current November composition contract. Mandatory in the notification-group
-- fixture and full-history disposable QA; the July lifecycle fixture cannot
-- supply this later consent wrapper. No production execution is permitted.
begin;

do $$
declare
  definition text;
  lifecycle_kind text;
begin
  select pg_get_functiondef(
    'private.activity_kind_push_enabled(uuid,text)'::regprocedure
  ) into definition;
  if definition not ilike '%private.notification_group_allowed(p_recipient,''friend_activity'')%'
     or definition not ilike '%private.notification_groups_base_activity_kind_push_enabled(p_recipient,p_kind)%'
     or has_function_privilege('anon',
       'private.activity_kind_push_enabled(uuid,text)', 'execute')
     or has_function_privilege('authenticated',
       'private.activity_kind_push_enabled(uuid,text)', 'execute')
     or has_function_privilege('anon',
       'private.notification_groups_base_activity_kind_push_enabled(uuid,text)', 'execute')
     or has_function_privilege('authenticated',
       'private.notification_groups_base_activity_kind_push_enabled(uuid,text)', 'execute') then
    raise exception 'Friend activity wrapper lost independent consent or private delegation';
  end if;
  select pg_get_functiondef(
    'private.notification_groups_base_activity_kind_push_enabled(uuid,text)'::regprocedure
  ) into definition;
  foreach lifecycle_kind in array array[
    'collaborative_list_invitation_accepted',
    'collaborative_list_invitation_declined',
    'collaborative_list_invitation_cancelled',
    'collaborative_list_role_changed',
    'collaborative_list_member_removed',
    'collaborative_list_member_left',
    'collaborative_list_ownership_transferred',
    'collaborative_list_deleted'
  ] loop
    if definition not ilike '%when ' || quote_literal(lifecycle_kind)
         || '%preference.collaborative_list_invitations%' then
      raise exception 'push preference mapping is missing for %', lifecycle_kind;
    end if;
  end loop;
end;
$$;

-- Exercise the composed preference gate as well as inspecting its delegates.
-- These owner-bound changes use only disposable fixture users and roll back.
do $$
declare
  actor uuid;
  groups jsonb;
  lifecycle_kind text;
  lifecycle_kinds text[] := array[
    'collaborative_list_invitation_accepted',
    'collaborative_list_invitation_declined',
    'collaborative_list_invitation_cancelled',
    'collaborative_list_role_changed',
    'collaborative_list_member_removed',
    'collaborative_list_member_left',
    'collaborative_list_ownership_transferred',
    'collaborative_list_deleted'
  ];
begin
  select id into actor from public.users
  where private.is_live_account_as(id)
  order by id limit 1;
  if actor is null then
    raise exception 'lifecycle preference suite requires one live fixture user';
  end if;
  perform set_config('request.jwt.claim.sub',actor::text,true);
  perform set_config('request.jwt.claims',
    jsonb_build_object('sub',actor,'role','authenticated')::text,true);
  perform set_config('request.headers','{}',true);
  if auth.uid() is distinct from actor then
    raise exception 'lifecycle preference fixture actor does not match authenticated context';
  end if;
  groups := public.get_notification_groups_v1();
  groups := public.set_notification_group_v1(
    'friend_activity',false,(groups->>'revision')::bigint,gen_random_uuid(),'UTC');
  foreach lifecycle_kind in array lifecycle_kinds loop
    if private.activity_kind_push_enabled(actor,lifecycle_kind) is distinct from false then
      raise exception 'Friend activity OFF allowed lifecycle push for %',lifecycle_kind;
    end if;
  end loop;

  groups := public.set_notification_group_v1(
    'reminders',true,(groups->>'revision')::bigint,gen_random_uuid(),'UTC');
  if (groups->>'reminders_enabled')::boolean is distinct from true
     or (groups->>'friend_activity_enabled')::boolean is distinct from false
     or (groups->>'any_push_enabled')::boolean is distinct from true then
    raise exception 'Reminders ON did not preserve independent Friend activity OFF';
  end if;
  foreach lifecycle_kind in array lifecycle_kinds loop
    if private.activity_kind_push_enabled(actor,lifecycle_kind) is distinct from false then
      raise exception 'Reminder transport implicitly authorized lifecycle push for %',lifecycle_kind;
    end if;
  end loop;

  groups := public.set_notification_group_v1(
    'friend_activity',true,(groups->>'revision')::bigint,gen_random_uuid(),'UTC');
  foreach lifecycle_kind in array lifecycle_kinds loop
    if private.activity_kind_push_enabled(actor,lifecycle_kind) is distinct from true then
      raise exception 'Explicit Friend activity ON did not authorize lifecycle kind %',lifecycle_kind;
    end if;
  end loop;
  if private.activity_kind_push_enabled(actor,'unknown_lifecycle_kind') is distinct from false then
    raise exception 'unknown lifecycle push kind did not fail closed';
  end if;

  -- An older client's category opt-out must still narrow the group, even when
  -- other social categories and Reminders keep remote registration enabled.
  perform public.set_notification_preferences_v1(true,true,true,false,true,true,true,true);
  foreach lifecycle_kind in array lifecycle_kinds loop
    if private.activity_kind_push_enabled(actor,lifecycle_kind) is distinct from false then
      raise exception 'legacy collaborative category OFF was ignored for %',lifecycle_kind;
    end if;
  end loop;
  groups := public.get_notification_groups_v1();
  if (groups->>'friend_activity_enabled')::boolean is distinct from true then
    raise exception 'narrowing one legacy category unexpectedly disabled the social group';
  end if;
  groups := public.set_notification_group_v1(
    'friend_activity',false,(groups->>'revision')::bigint,gen_random_uuid(),'UTC');
  if (groups->>'reminders_enabled')::boolean is distinct from true
     or (groups->>'any_push_enabled')::boolean is distinct from true then
    raise exception 'Friend activity OFF disabled Reminders or shared registration';
  end if;
end;
$$;

rollback;

select 'notification_group_lifecycle_security_passed' as result;
