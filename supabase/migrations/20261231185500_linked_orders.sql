begin;

-- A relationship has no shared content or audience. No host owns the other
-- members' posts. Removing a source cancels just that source's invitations.
create table private.linked_orders (
  visit_id uuid primary key,
  user_id uuid not null,
  group_id uuid not null,
  accepted_invitation_id uuid unique,
  foreign key (visit_id,user_id) references public.visits(id,user_id) on delete cascade,
  unique (group_id,user_id)
);
create index linked_orders_user_idx on private.linked_orders(user_id);

create table private.linked_order_invitations (
  id uuid primary key default gen_random_uuid(),
  source_visit_id uuid not null references private.linked_orders(visit_id) on delete cascade,
  recipient_id uuid not null references public.users(id) on delete cascade,
  expires_at timestamptz not null default (now() + interval '48 hours'),
  unique (source_visit_id,recipient_id)
);
create index linked_invitations_recipient_idx on private.linked_order_invitations(recipient_id,expires_at);

-- The sender may lose a publication response after somebody has already
-- declined. Preserve the operation identity without retaining recipient data.
create table private.linked_order_receipts (
  visit_id uuid not null,
  request_id uuid not null,
  user_id uuid not null,
  primary key(visit_id,request_id),
  foreign key(visit_id,user_id) references public.visits(id,user_id) on delete cascade
);
alter table private.linked_order_receipts enable row level security;
alter table private.linked_orders enable row level security;
alter table private.linked_order_invitations enable row level security;
revoke all on private.linked_orders,private.linked_order_invitations,private.linked_order_receipts from public,anon,authenticated;

-- The SDK may refresh Authorization after an account switch. A pinned actor
-- only narrows access. Never use the header to decide who the caller is.
create function private.feed_actor_v1(p_require_pin boolean)
returns uuid language plpgsql stable security definer set search_path='' as $$
declare
  actor uuid := auth.uid();
  pin text := nullif(current_setting('request.headers',true),'')::jsonb->>'x-mugshot-account-id';
begin
  if actor is null or not private.is_live_account_as(actor) then
    raise exception 'authentication required' using errcode='28000';
  end if;
  if (p_require_pin or pin is not null) and lower(pin) is distinct from actor::text then
    raise exception 'request account changed' using errcode='42501';
  end if;
  return actor;
end $$;

create function private.linkable_order_v1(v public.visits)
returns boolean language sql stable set search_path='' as $$
  select coalesce(v.visibility='friends' and v.upload_state='complete'
    and v.cafe_id is not null and lower(btrim(v.context_type))='cafe'
    and (v.cafe_session_id is null or v.cafe_session_role='primary'),false)
$$;

-- Stale singleton rows left by an expired invitation or cascade have no
-- authority and never prevent the owner from accepting another invitation.
create function private.order_group_active_v1(p_visit uuid, p_group uuid)
returns boolean language sql stable set search_path='' as $$
  select exists(select 1 from private.linked_orders m
      where m.group_id=p_group and m.visit_id<>p_visit)
    or exists(select 1 from private.linked_order_invitations i
      where i.source_visit_id=p_visit and i.expires_at>now())
$$;

create function public.get_linked_orders_v1(p_visit_ids uuid[])
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid := private.feed_actor_v1(true);
begin
  if cardinality(p_visit_ids)>500 then
    raise exception 'too many requested orders' using errcode='22023';
  end if;
  return (
    with anchors as materialized (
      -- Knowing a hidden visit ID must not reveal even a visible sibling.
      select distinct m.group_id
      from private.linked_orders m join public.visits v on v.id=m.visit_id
      where m.visit_id=any(p_visit_ids) and private.linkable_order_v1(v)
        and private.profile_visit_visible_v2(m.visit_id,actor)
        and private.order_group_active_v1(m.visit_id,m.group_id)
    ), members as materialized (
      select m.group_id,m.visit_id,m.user_id,v.created_at
      from anchors a join private.linked_orders m using(group_id)
      join public.visits v on v.id=m.visit_id
      where private.linkable_order_v1(v) and private.profile_visit_visible_v2(m.visit_id,actor)
    ), groups_for_viewer as (
      select m.group_id,array_agg(m.visit_id order by m.created_at desc,m.visit_id desc) visit_ids
      from members m
      where not exists (select 1 from members peer where peer.group_id=m.group_id
        and private.blocked_between(m.user_id,peer.user_id))
      group by m.group_id
      having count(*)>=2 or bool_or(m.user_id=actor)
    ), pending as (
      -- Multiple friends can invite the same person. Show one actionable
      -- invitation per group to that person and each sender only their own.
      select distinct on (m.group_id,i.recipient_id) i.id,m.group_id,i.source_visit_id,
             m.user_id sender_id,i.recipient_id,i.expires_at
      from private.linked_order_invitations i
      join private.linked_orders m on m.visit_id=i.source_visit_id
      join public.visits v on v.id=m.visit_id
      where (i.recipient_id=actor or m.user_id=actor) and i.expires_at>now()
        and private.linkable_order_v1(v)
        and private.profile_visit_visible_v2(m.visit_id,i.recipient_id)
        and private.can_view_user_as(i.recipient_id,m.user_id)
        and private.can_socially_mutate_as(m.user_id)
        and not exists (select 1 from private.linked_orders peer where peer.group_id=m.group_id
            and (peer.user_id=i.recipient_id or private.blocked_between(peer.user_id,i.recipient_id)))
      order by m.group_id,i.recipient_id,i.expires_at,i.id
    )
    select jsonb_build_object(
      'groups',coalesce((select jsonb_agg(g order by g.group_id) from groups_for_viewer g),'[]'::jsonb),
      'invitations',coalesce((select jsonb_agg(i order by i.expires_at desc,i.id) from pending i),'[]'::jsonb)
    )
  );
end $$;

-- Called only after locking the actor's eligible visit and confirming the
-- relationship. A queued revision can delay delivery but cannot grant access.
create function private.require_order_audience_v1(p_visit uuid,p_actor uuid,p_viewers uuid[])
returns void language plpgsql stable set search_path='' as $$
begin
  if not exists(select 1 from unnest(p_viewers) viewer
      where private.profile_visit_visible_v2(p_visit,viewer) is not true) then
    return;
  end if;
  if p_actor=auth.uid() and exists(select 1 from private.screening_jobs j
      where j.subject_kind='visit' and j.subject_id=p_visit and j.owner_id=p_actor
        and j.state='pending' and not private.screening_approved_v1('visit',p_visit))
    and not exists(select 1 from unnest(p_viewers) viewer
      where private.profile_owner_visible_v2(p_actor,viewer) is not true) then
    raise exception 'order awaiting screening' using errcode='MS001';
  end if;
  raise exception 'invitation unavailable' using errcode='42501';
end $$;

create function public.invite_linked_orders_v1(p_visit_id uuid,p_recipient_ids uuid[],p_request_id uuid default null)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  actor uuid := private.feed_actor_v1(true);
  target uuid;
  gid uuid;
  recipients uuid[];
begin
  if exists(select 1 from private.linked_order_receipts r where r.visit_id=p_visit_id
      and r.request_id=p_request_id and r.user_id=actor) then return true; end if;
  select array_agg(distinct r) into recipients from unnest(p_recipient_ids) r;
  if coalesce(cardinality(recipients),0) not between 1 and 100 then
    raise exception 'invalid invitation count' using errcode='22023';
  end if;
  perform private.lock_social_pairs_v1(actor,recipients,true);
  -- Direct unfriend deletes may not acquire a social advisory lock. Hold
  -- both directed friend edges so their cleanup trigger sees any new invite.
  perform 1 from public.friends f
    where (f.user_id=actor and f.friend_user_id=any(recipients))
       or (f.friend_user_id=actor and f.user_id=any(recipients))
    order by f.user_id,f.friend_user_id for key share;
  perform 1 from public.visits v where v.id=p_visit_id and v.user_id=actor
    and private.linkable_order_v1(v) and private.can_socially_mutate_as(actor)
    and private.profile_visit_visible_v2(v.id,actor) for update;
  if not found then raise exception 'order unavailable' using errcode='42501'; end if;
  if exists(select 1 from unnest(recipients) recipient where recipient is null or recipient=actor
      or not private.confirmed_friends(recipient,actor) or not private.can_view_user_as(recipient,actor)) then
    raise exception 'invitation unavailable' using errcode='42501';
  end if;
  perform private.require_order_audience_v1(p_visit_id,actor,recipients);
  if p_request_id is not null then
    insert into private.linked_order_receipts values(p_visit_id,p_request_id,actor) on conflict do nothing;
    if not found then return true; end if;
  end if;
  -- A new visit association must get a new identity after the previous
  -- gathering dissolved, even if the final invitation merely timed out.
  delete from private.linked_orders m where m.visit_id=p_visit_id
    and not private.order_group_active_v1(m.visit_id,m.group_id);
  insert into private.linked_orders(visit_id,user_id,group_id)
    values(p_visit_id,actor,gen_random_uuid()) on conflict (visit_id) do nothing;
  select m.group_id into strict gid from private.linked_orders m where m.visit_id=p_visit_id;
  perform pg_advisory_xact_lock(hashtextextended('linked-orders:'||gid,0));

  foreach target in array recipients loop
    -- Do not disclose a hidden member or a block between third parties.
    if exists (select 1 from private.linked_orders m where m.group_id=gid
          and (m.user_id=target or private.blocked_between(m.user_id,target))) then
      continue;
    end if;
    insert into private.linked_order_invitations as prior(source_visit_id,recipient_id)
      values(p_visit_id,target)
      on conflict(source_visit_id,recipient_id) do update set
        id=excluded.id,expires_at=excluded.expires_at where prior.expires_at<=now();
  end loop;
  return true;
end $$;

create function public.accept_linked_order_v1(p_invitation_id uuid,p_visit_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  actor uuid := private.feed_actor_v1(true);
  gid uuid;
  source_id uuid;
  sender uuid;
  existing private.linked_orders;
begin
  -- The token is the operation identity. An accepted token can replay only
  -- for the same contribution while its membership is still intact.
  if exists (select 1 from private.linked_orders m where m.accepted_invitation_id=p_invitation_id
      and m.visit_id=p_visit_id and m.user_id=actor) then return true; end if;
  select m.group_id,m.visit_id,m.user_id into gid,source_id,sender
    from private.linked_order_invitations i join private.linked_orders m on m.visit_id=i.source_visit_id
    where i.id=p_invitation_id and i.recipient_id=actor;
  if not found then raise exception 'invitation unavailable' using errcode='42501'; end if;

  perform private.lock_social_pairs_v1(actor,
    array(select m.user_id from private.linked_orders m where m.group_id=gid),true);
  perform 1 from public.friends f
    where (f.user_id=actor and f.friend_user_id=sender)
       or (f.friend_user_id=actor and f.user_id=sender)
    order by f.user_id,f.friend_user_id for key share;
  perform 1 from public.visits v where v.id=source_id or (v.id=p_visit_id and v.user_id=actor)
    order by v.id for update;
  perform pg_advisory_xact_lock(hashtextextended('linked-orders:'||gid,0));
  select m.* into existing from private.linked_orders m where m.visit_id=p_visit_id and m.user_id=actor;
  if found then
    if existing.accepted_invitation_id=p_invitation_id then return true; end if;
    if private.order_group_active_v1(p_visit_id,existing.group_id) then
      raise exception 'order unavailable' using errcode='42501';
    end if;
  end if;

  perform 1 from private.linked_order_invitations i
    join private.linked_orders m on m.visit_id=i.source_visit_id
    join public.visits origin on origin.id=m.visit_id
    join public.visits candidate on candidate.id=p_visit_id and candidate.user_id=actor
    where i.id=p_invitation_id and m.group_id=gid and i.recipient_id=actor
      and i.expires_at>clock_timestamp() and candidate.cafe_id=origin.cafe_id
      and private.linkable_order_v1(origin) and private.linkable_order_v1(candidate)
      and private.profile_visit_visible_v2(origin.id,actor)
      and private.profile_visit_visible_v2(candidate.id,actor)
      and private.can_socially_mutate_as(actor) and private.can_socially_mutate_as(sender)
      and not exists (select 1 from private.linked_orders peer where peer.group_id=gid
          and (peer.user_id=actor or private.blocked_between(peer.user_id,actor)))
    for update of i;
  if not found then raise exception 'invitation unavailable' using errcode='42501'; end if;

  perform private.require_order_audience_v1(p_visit_id,actor,array[sender]);
  if existing.visit_id is not null then
    delete from private.linked_orders m where m.visit_id=p_visit_id and m.user_id=actor;
  end if;
  insert into private.linked_orders(visit_id,user_id,group_id,accepted_invitation_id)
    values(p_visit_id,actor,gid,p_invitation_id);
  delete from private.linked_order_invitations i using private.linked_orders m
    where m.visit_id=i.source_visit_id and m.group_id=gid and i.recipient_id=actor;
  return true;
end $$;

-- Deleting nothing is a successful retry. An unrelated caller learns nothing
-- about the supplied identifiers and cannot affect any row.
create function public.dismiss_linked_order_v1(p_invitation_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  actor uuid := private.feed_actor_v1(true);
  gid uuid;
  recipient uuid;
begin
  select m.group_id,i.recipient_id into gid,recipient
    from private.linked_order_invitations i join private.linked_orders m on m.visit_id=i.source_visit_id
    where i.id=p_invitation_id and actor in (m.user_id,i.recipient_id);
  if not found then return true; end if;
  perform pg_advisory_xact_lock(hashtextextended('linked-orders:'||gid,0));
  -- Declining closes duplicate pending requests for this gathering.
  -- Withdrawing only cancels the requesting member's own invitation.
  if actor=recipient then
    delete from private.linked_order_invitations i using private.linked_orders m
      where i.source_visit_id=m.visit_id and m.group_id=gid and i.recipient_id=actor
        and exists(select 1 from private.linked_order_invitations x where x.id=p_invitation_id);
  else
    delete from private.linked_order_invitations i using private.linked_orders m
      where i.id=p_invitation_id and m.visit_id=i.source_visit_id and m.user_id=actor;
  end if;
  return true;
end $$;

create function public.leave_linked_order_v1(p_visit_id uuid,p_group_id uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid := private.feed_actor_v1(true);
begin
  perform 1 from public.visits v where v.id=p_visit_id and v.user_id=actor for update;
  if not found then return true; end if;
  perform pg_advisory_xact_lock(hashtextextended('linked-orders:'||p_group_id,0));
  delete from private.linked_orders m
    where m.visit_id=p_visit_id and m.user_id=actor and m.group_id=p_group_id;
  return true;
end $$;

create function private.unlink_changed_order_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  if new.cafe_id is distinct from old.cafe_id or new.user_id is distinct from old.user_id
      or not private.linkable_order_v1(new) then
    delete from private.linked_orders m where m.visit_id=old.id;
  end if;
  return null;
end $$;
create trigger unlink_changed_order after update of visibility,upload_state,cafe_id,user_id,context_type,
    cafe_session_id,cafe_session_role on public.visits
  for each row execute function private.unlink_changed_order_v1();

create function private.close_order_connection_v1()
returns trigger language plpgsql security definer set search_path='' as $$
declare a uuid; b uuid;
begin
  if tg_op='DELETE' then
    a:=old.user_id; b:=old.friend_user_id;
  else
    a:=new.blocker_id; b:=new.blocked_id;
    -- Sever the blocker's own link only, without editing a post or disbanding
    -- the gathering for the remaining members. Unblocking cannot restore it.
    delete from private.linked_orders m using private.linked_orders peer
      where m.user_id=a and peer.user_id=b and m.group_id=peer.group_id;
  end if;
  delete from private.linked_order_invitations i using private.linked_orders m
    where m.visit_id=i.source_visit_id and
      ((m.user_id=a and i.recipient_id=b) or (m.user_id=b and i.recipient_id=a));
  return null;
end $$;
create trigger close_order_invites after delete on public.friends
  for each row execute function private.close_order_connection_v1();
create trigger close_blocked_orders after insert on public.user_blocks
  for each row execute function private.close_order_connection_v1();

revoke all on function private.feed_actor_v1(boolean), private.linkable_order_v1(public.visits),
  private.order_group_active_v1(uuid,uuid),private.require_order_audience_v1(uuid,uuid,uuid[]),
  private.unlink_changed_order_v1(),
  private.close_order_connection_v1() from public,anon,authenticated;
revoke all on function public.get_linked_orders_v1(uuid[]),
  public.invite_linked_orders_v1(uuid,uuid[],uuid),public.accept_linked_order_v1(uuid,uuid),
  public.dismiss_linked_order_v1(uuid),public.leave_linked_order_v1(uuid,uuid)
  from public,anon,authenticated;
grant execute on function public.get_linked_orders_v1(uuid[]),
  public.invite_linked_orders_v1(uuid,uuid[],uuid),public.accept_linked_order_v1(uuid,uuid),
  public.dismiss_linked_order_v1(uuid),public.leave_linked_order_v1(uuid,uuid)
  to authenticated;
commit;
