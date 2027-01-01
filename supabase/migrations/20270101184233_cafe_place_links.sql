begin;

-- Links and review data have their own lifetime. Never write a Google
-- candidate into a public cafe, a social post, a saved list or a visit.
create table private.cafe_place_links (
  id uuid primary key default gen_random_uuid(),
  cafe_id uuid references public.cafes(id) on delete cascade,
  apple_id text check (length(apple_id) between 1 and 256 and apple_id ~ '^[A-Za-z0-9_-]+$'),
  google_id text not null check (length(google_id) between 1 and 512 and google_id ~ '^[A-Za-z0-9_-]+$'),
  state text not null default 'pending' check (state in ('pending','verified','held','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  check (cafe_id is not null or apple_id is not null),
  check (state <> 'verified' or reviewed_at is not null)
);
create unique index cafe_place_one_cafe on private.cafe_place_links(cafe_id) where state='verified';
create unique index cafe_place_one_apple on private.cafe_place_links(apple_id) where state='verified';
create unique index cafe_place_one_google on private.cafe_place_links(google_id) where state='verified';
create index cafe_place_by_cafe on private.cafe_place_links(cafe_id);
create index cafe_place_review on private.cafe_place_links(state,created_at);

create table private.cafe_place_reports (
  link_id uuid not null references private.cafe_place_links(id) on delete cascade,
  reporter_id uuid not null references public.users(id) on delete cascade,
  reported_at timestamptz not null default now(),
  primary key(link_id,reporter_id)
);
create index cafe_place_reports_by_user on private.cafe_place_reports(reporter_id);

-- User suggestions can only enter this inbox. A service reviewer must
-- independently validate the pair and stage it via the separate admin RPC.
create table private.cafe_place_suggestions (
  id uuid primary key default gen_random_uuid(),
  cafe_id uuid references public.cafes(id) on delete cascade,
  apple_id text check (length(apple_id) between 1 and 256 and apple_id ~ '^[A-Za-z0-9_-]+$'),
  google_id text not null check (length(google_id) between 1 and 512 and google_id ~ '^[A-Za-z0-9_-]+$'),
  submitted_by uuid not null references public.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  superseded_at timestamptz,
  check (cafe_id is not null or apple_id is not null)
);
create index cafe_place_suggestions_by_user on private.cafe_place_suggestions(submitted_by,created_at);
create index cafe_place_suggestions_by_cafe on private.cafe_place_suggestions(cafe_id);
alter table private.cafe_place_links enable row level security;
alter table private.cafe_place_reports enable row level security;
alter table private.cafe_place_suggestions enable row level security;
revoke all on private.cafe_place_links, private.cafe_place_reports, private.cafe_place_suggestions
  from public, anon, authenticated;

-- A change during review invalidates the original decision, even if the
-- record later changes back. A no-op provider refresh keeps its links.
create function private.hold_changed_cafe_links_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  update private.cafe_place_links set state='held'
   where cafe_id=new.id and state in ('pending','verified');
  update private.cafe_place_suggestions set superseded_at=now()
   where cafe_id=new.id and superseded_at is null;
  return null;
end $$;
create trigger hold_changed_cafe_links after update on public.cafes
for each row when (
  (old.name,old.address,old.city,old.country,old.latitude,old.longitude,
   old.apple_maps_place_id,old.apple_place_id,old.google_place_id)
  is distinct from
  (new.name,new.address,new.city,new.country,new.latitude,new.longitude,
   new.apple_maps_place_id,new.apple_place_id,new.google_place_id)
) execute function private.hold_changed_cafe_links_v1();

-- A provider-pair may have been independently verified before anyone
-- saved this cafe. Bind it only on provider attestation, not client INSERT.
create function private.attach_verified_cafe_links_v1()
returns trigger language plpgsql security definer set search_path='' as $$
declare c public.cafes;
begin
  select * into c from public.cafes where id=new.cafe_id;
  update private.cafe_place_links l set cafe_id=c.id
   where l.cafe_id is null and l.state='verified' and l.reviewed_at > now()-interval '12 months'
     and ((new.provider='apple' and l.apple_id=c.apple_maps_place_id)
       or (new.provider='google' and l.google_id=c.google_place_id))
     and (c.apple_maps_place_id is null or c.apple_maps_place_id=l.apple_id)
     and (c.google_place_id is null or c.google_place_id=l.google_id)
     and not exists (select 1 from private.cafe_place_links other where other.cafe_id=c.id and other.state='verified')
     and not exists (select 1 from public.cafes other where other.id<>c.id
       and (other.apple_maps_place_id=l.apple_id or other.google_place_id=l.google_id));
  return null;
end $$;
create trigger attach_verified_cafe_links after update of verified_at on private.cafe_catalog_admission
for each row when (new.verified_at is not null) execute function private.attach_verified_cafe_links_v1();

-- Preserve the provider verifier's account, request-shape and attestation
-- checks. Public provider IDs alone never activate a private match.
create or replace function public.accept_verified_cafe_v1(p_actor uuid,p_provider text,p_place_id text,p_place jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 target public.cafes;
 linked record;
 lat double precision;
 lon double precision;
 untrusted_submission boolean;
begin
 if not private.is_live_account_as(p_actor) then raise exception 'account unavailable' using errcode='42501';end if;
 if p_provider not in ('apple','google') or p_provider is null
 or p_place_id is null or (length(p_place_id)>256 or p_place_id !~ '^[A-Za-z0-9_-]+$')
 or jsonb_typeof(p_place) is distinct from 'object'
 or p_place-array['name','address','city','country','latitude','longitude']::text[] <> '{}'::jsonb
 or length(btrim(p_place->>'name')) not between 1 and 300
 or length(btrim(p_place->>'address')) not between 1 and 2000
 or p_place->>'name' is null or p_place->>'address' is null then
 raise exception 'invalid place' using errcode='22023';end if;
 lat:=(p_place->>'latitude')::double precision;lon:=(p_place->>'longitude')::double precision;
 if lat is null or lon is null or not(lat between -90 and 90) or not(lon between -180 and 180) then
 raise exception 'invalid coordinates' using errcode='22023';end if;
 -- Coordinate with manual decisions and the first admission via either
 -- provider. Keep the old per-provider lock for callers already in flight.
 perform pg_advisory_xact_lock(hashtextextended('cafe_place_review_v1',0));
 perform pg_advisory_xact_lock(hashtextextended('cafe:'||p_provider||':'||p_place_id,0));
 select * into target from public.cafes where
 (p_provider='apple' and apple_maps_place_id=p_place_id) or
 (p_provider='google' and google_place_id=p_place_id) for update;
 if target.id is null then
  -- Avoid duplicating a verified storefront if the second provider is
  -- only in the private mapping. Do not replace one provider's canonical
  -- fields with the other's formatting, or expose a private submission.
  select c as cafe, l.id as link_id into linked from private.cafe_place_links l
    join public.cafes c on c.id=l.cafe_id
  where l.state='verified' and l.reviewed_at>now()-interval '12 months'
    and ((p_provider='apple' and l.apple_id=p_place_id)
      or (p_provider='google' and l.google_id=p_place_id))
  for share of c;
  if found then
   target := linked.cafe;
   if not private.can_read_cafe_catalog_as(target.id,p_actor)
    or exists (select 1 from private.cafe_place_reports
               where link_id=linked.link_id and reporter_id=p_actor) then
    raise exception 'cafe unavailable' using errcode='42501';
   end if;
   return to_jsonb(target);
  end if;
  insert into public.cafes(name,address,city,country,latitude,longitude,apple_maps_place_id,google_place_id)
  values(p_place->>'name',p_place->>'address',p_place->>'city',p_place->>'country',lat,lon,
   case when p_provider='apple' then p_place_id end,case when p_provider='google' then p_place_id end)
  returning * into target;
 else
  -- Keep persisted modern IDs on refresh. Never make an unverified
  -- client-supplied peer identifier public by attesting the other provider.
  untrusted_submission := exists (
   select 1 from private.cafe_catalog_admission a where a.cafe_id=target.id
    and a.submitted_by is not null and a.verified_at is null
  );
  update public.cafes set name=p_place->>'name',address=p_place->>'address',city=p_place->>'city',
   country=p_place->>'country',latitude=lat,longitude=lon,website_url=null,apple_place_id=null,
   apple_maps_place_id=case when p_provider='apple' or not untrusted_submission then target.apple_maps_place_id end,
   google_place_id=case when p_provider='google' or not untrusted_submission then target.google_place_id end
  where id=target.id returning * into target;
 end if;
 insert into private.cafe_catalog_admission(cafe_id,submitted_by,verified_at,provider)
 values(target.id,p_actor,now(),p_provider) on conflict(cafe_id) do update
 set verified_at=excluded.verified_at,provider=excluded.provider;
 return to_jsonb(target);
end;
$$;

-- Reviewer writes are infrequent. Serialize the stage/decide pair of
-- operations and enforce uniqueness independently with partial indexes.
create function public.stage_cafe_place_link_v1(p_cafe_id uuid,p_apple_id text,p_google_id text)
returns uuid language plpgsql security definer set search_path='' as $$
declare
  c public.cafes;
  apple text := p_apple_id;
  candidate uuid;
begin
  if (p_cafe_id is null and apple is null) or p_google_id is null
    or length(p_google_id)>512 or p_google_id !~ '^[A-Za-z0-9_-]+$'
    or length(apple)>256 or apple !~ '^[A-Za-z0-9_-]+$' then
    raise exception 'invalid cafe identifiers' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('cafe_place_review_v1',0));
  if p_cafe_id is not null then
    select * into strict c from public.cafes where id=p_cafe_id for share;
    apple := coalesce(apple,c.apple_maps_place_id);
    if c.apple_maps_place_id is not null and apple<>c.apple_maps_place_id then
      raise exception 'conflicting Apple ID' using errcode='22023';
    end if;
  else
    select * into c from public.cafes where apple_maps_place_id=apple for share;
    if not found then
      -- Google may have been the first successful provider admission.
      -- Preserve the exact binding for retries and annual re-review.
      select cafe.* into c from public.cafes cafe
      join private.cafe_place_links l on l.cafe_id=cafe.id
       where l.state='verified' and l.apple_id=apple and l.google_id=p_google_id
       for share of cafe;
    end if;
  end if;
  select id into candidate from private.cafe_place_links
   where cafe_id is not distinct from c.id and apple_id is not distinct from apple
     and google_id=p_google_id
     and ((state='pending' and created_at>now()-interval '30 days')
       or (state='verified' and reviewed_at>now()-interval '12 months'))
   order by reviewed_at desc nulls last limit 1;
  if found then return candidate; end if;
  insert into private.cafe_place_links(cafe_id,apple_id,google_id) values(c.id,apple,p_google_id)
   returning id into candidate;
  return candidate;
end $$;

create function public.review_cafe_place_link_v1(p_candidate_id uuid,p_approve boolean)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  candidate private.cafe_place_links;
begin
  perform pg_advisory_xact_lock(hashtextextended('cafe_place_review_v1',0));
  -- Match the row-lock order of a catalog correction: cafe, then link.
  perform 1 from public.cafes c join private.cafe_place_links l on c.id=l.cafe_id
    where l.id=p_candidate_id for share of c;
  select * into candidate from private.cafe_place_links where id=p_candidate_id for update;
  if not found or p_approve is null then return false; end if;
  if not p_approve then
    update private.cafe_place_links set state='rejected',reviewed_at=now() where id=candidate.id;
    return true;
  end if;
  if candidate.state='verified' then return candidate.reviewed_at>now()-interval '12 months'; end if;
  if candidate.state<>'pending' then return false; end if;

  -- Existing raw IDs are collision guards only. Approval cannot silently
  -- reassign an ID from another branch or resolve a conflicting catalog.
  if candidate.created_at<=now()-interval '30 days'
    or exists (select 1 from public.cafes c where c.id=candidate.cafe_id
      and ((c.apple_maps_place_id is not null and c.apple_maps_place_id is distinct from candidate.apple_id)
        or (c.google_place_id is not null and c.google_place_id<>candidate.google_id)))
    or exists (select 1 from public.cafes c where c.id is distinct from candidate.cafe_id
      and (c.apple_maps_place_id=candidate.apple_id or c.google_place_id=candidate.google_id))
    or exists (select 1 from private.cafe_place_links l
      where l.state='verified' and l.reviewed_at>now()-interval '12 months'
        and (l.cafe_id=candidate.cafe_id or l.apple_id=candidate.apple_id or l.google_id=candidate.google_id)) then
    update private.cafe_place_links set state='held' where id=candidate.id;
    return false;
  end if;
  update private.cafe_place_links l set state='held'
    where l.id<>candidate.id and l.state in ('pending','verified')
      and (l.cafe_id=candidate.cafe_id or l.apple_id=candidate.apple_id or l.google_id=candidate.google_id);
  update private.cafe_place_links set state='verified',reviewed_at=now() where id=candidate.id;
  return true;
end $$;

-- Supplying an Apple ID never bypasses catalog visibility. A lookup from
-- MapKit alone can only resolve an exact externally approved storefront or
-- an approved link to a cafe the caller can see. No location search here.
create function private.visible_cafe_place_link_v1(p_actor uuid,p_cafe_id uuid,p_apple_id text)
returns private.cafe_place_links language sql stable security definer set search_path='' as $$
  select l.* from private.cafe_place_links l
  where l.state='verified' and l.reviewed_at>now()-interval '12 months'
    and (p_cafe_id is not null or p_apple_id is not null)
    and (p_cafe_id is null or l.cafe_id=p_cafe_id)
    and (p_apple_id is null or l.apple_id=p_apple_id)
    and (l.cafe_id is null or private.can_read_cafe_catalog_as(l.cafe_id,p_actor))
    and not exists (
      select 1 from public.cafes other where other.id is distinct from l.cafe_id
       and (other.apple_maps_place_id=l.apple_id or other.google_place_id=l.google_id))
$$;

create function public.get_cafe_place_link_v1(p_cafe_id uuid,p_apple_id text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
  actor uuid := private.feed_actor_v1(true);
  link private.cafe_place_links := private.visible_cafe_place_link_v1(actor,p_cafe_id,p_apple_id);
begin
  if exists (select 1 from private.cafe_place_reports where link_id=link.id and reporter_id=actor) then
    return jsonb_build_object('google_id',null);
  end if;
  return jsonb_build_object('google_id',link.google_id);
end $$;

create function public.report_cafe_place_link_v1(p_cafe_id uuid,p_apple_id text,p_google_id text)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  actor uuid := private.feed_actor_v1(true);
  link private.cafe_place_links := private.visible_cafe_place_link_v1(actor,p_cafe_id,p_apple_id);
begin
  if link.id is null or link.google_id is distinct from p_google_id then return false; end if;
  -- One report only hides this version from the reporter, never everyone.
  insert into private.cafe_place_reports(link_id,reporter_id) values(link.id,actor)
    on conflict do nothing;
  return true;
end $$;

create function public.propose_cafe_place_link_v1(p_cafe_id uuid,p_apple_id text,p_google_id text)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  actor uuid := private.feed_actor_v1(true);
  current_suggestion private.cafe_place_suggestions;
begin
  if (p_cafe_id is null and p_apple_id is null)
    or length(p_apple_id)>256 or p_apple_id !~ '^[A-Za-z0-9_-]+$'
    or p_google_id is null or length(p_google_id)>512 or p_google_id !~ '^[A-Za-z0-9_-]+$' then
    return false;
  end if;
  if p_cafe_id is not null then
    perform 1 from public.cafes c where c.id=p_cafe_id
      and private.can_read_cafe_catalog_as(c.id,actor)
      and (p_apple_id is null or c.apple_maps_place_id is null or p_apple_id=c.apple_maps_place_id)
      for share;
    if not found then return false; end if;
  end if;

  perform pg_advisory_xact_lock(hashtextextended('cafe_place_suggest:'||actor::text,0));
  select * into current_suggestion from private.cafe_place_suggestions
   where submitted_by=actor and superseded_at is null
     and (cafe_id=p_cafe_id or apple_id=p_apple_id)
   order by created_at desc limit 1;
  if current_suggestion.google_id=p_google_id
    and current_suggestion.cafe_id is not distinct from p_cafe_id
    and current_suggestion.apple_id is not distinct from p_apple_id then
    return true;
  end if;
  if (select count(*) from private.cafe_place_suggestions
      where submitted_by=actor and created_at>now()-interval '1 hour')>=10 then
    return false;
  end if;
  update private.cafe_place_suggestions set superseded_at=now()
   where submitted_by=actor and superseded_at is null
     and (cafe_id=p_cafe_id or apple_id=p_apple_id);
  insert into private.cafe_place_suggestions(cafe_id,apple_id,google_id,submitted_by)
    values(p_cafe_id,p_apple_id,p_google_id,actor);
  return true;
end $$;

revoke all on function private.hold_changed_cafe_links_v1(),
  private.attach_verified_cafe_links_v1(),private.visible_cafe_place_link_v1(uuid,uuid,text)
  from public,anon,authenticated;
revoke all on function public.accept_verified_cafe_v1(uuid,text,text,jsonb),
  public.stage_cafe_place_link_v1(uuid,text,text),
  public.review_cafe_place_link_v1(uuid,boolean),public.get_cafe_place_link_v1(uuid,text),
  public.report_cafe_place_link_v1(uuid,text,text),public.propose_cafe_place_link_v1(uuid,text,text)
  from public,anon,authenticated;
grant execute on function public.accept_verified_cafe_v1(uuid,text,text,jsonb),
  public.stage_cafe_place_link_v1(uuid,text,text),
  public.review_cafe_place_link_v1(uuid,boolean) to service_role;
grant execute on function public.get_cafe_place_link_v1(uuid,text),
  public.report_cafe_place_link_v1(uuid,text,text),public.propose_cafe_place_link_v1(uuid,text,text)
  to authenticated;

commit;
