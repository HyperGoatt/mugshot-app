begin;

-- Absence preserves the historical shared rating. Advisory metadata is
-- separated from the reflection so a v1 upsert can never reset an opt-out.
create table private.withheld_context_ratings (
  visit_id uuid primary key references public.visits(id) on delete cascade
);
alter table private.withheld_context_ratings enable row level security;
revoke all on private.withheld_context_ratings from public,anon,authenticated;

-- A private source for the existing caller-authorized projections. It narrows
-- the score fields BEFORE serialization and never grants a new audience.
-- In particular, disclosing the original mean would reveal a hidden score.
create view private.feed_reflection_scores_v2 with (security_barrier=true) as
select r.schema_version,r.visit_id,r.user_id,r.sip_score,
  case when hidden.visit_id is null then r.context_score end context_score,
  case when hidden.visit_id is null then r.context_criteria else '[]'::jsonb end context_criteria,
  r.sip_raw_note,r.context_raw_note,r.raw_note_visibility,r.photo_fallback,r.home_make_again,
  case when hidden.visit_id is null then r.mugshot_score else r.sip_score end mugshot_score,
  r.created_at,r.updated_at
from public.visit_v3_reflections r
left join private.withheld_context_ratings hidden
  on hidden.visit_id=r.visit_id and r.user_id is distinct from (select auth.uid());
revoke all on private.feed_reflection_scores_v2 from public,anon,authenticated;

-- Retain exact signatures, caller binding, sanitization, moderation, share
-- capability checks and grants, including anonymous canonical post reads.
do $$
declare fn regprocedure; definition text;
begin
  foreach fn in array array[
    'public.get_visit_v3_reflection_v1(uuid)'::regprocedure,
    'public.get_visit_v3_feed_projections_v1(uuid[])'::regprocedure,
    'public.get_canonical_post_v1(uuid,text)'::regprocedure
  ] loop
    definition:=pg_get_functiondef(fn);
    if strpos(definition,'public.visit_v3_reflections reflection')=0 then
      raise exception 'unexpected reflection source for %',fn;
    end if;
    execute replace(definition,'public.visit_v3_reflections reflection',
      'private.feed_reflection_scores_v2 reflection');
  end loop;
end $$;

-- A private free-text criterion is not part of the shared revision.
create or replace function private.canonical_post_screening_text_v1(p_visit uuid)
returns text language sql stable security definer set search_path='' as $$
  select concat_ws(E'\n',
    case when v.brew_method_visible then v.brew_method end,
    case when v.equipment_visible then v.equipment end,
    case when r.raw_note_visibility in ('friends','everyone') then r.sip_raw_note end,
    case when r.raw_note_visibility in ('friends','everyone') then r.context_raw_note end,
    case when not exists (select 1 from private.withheld_context_ratings h where h.visit_id=p_visit)
      then (select string_agg(item->>'name',E'\n' order by ordinal)
            from jsonb_array_elements(coalesce(r.context_criteria,'[]'::jsonb)) with ordinality c(item,ordinal))
    end)
  from public.visits v left join public.visit_v3_reflections r on r.visit_id=v.id
  where v.id=p_visit and v.visibility in ('friends','everyone') and v.upload_state='complete'
$$;

-- Legacy session summaries, ranking and profile ranking consume the public
-- projection, not the owner snapshot. Do not allow a legacy replay to restore
-- the hidden rating. An independent next-move choice may remain visible.
create function private.enforce_context_rating_choice_v1()
returns trigger language plpgsql security definer set search_path='' as $$
begin
  -- A concurrent legacy publisher waits for the rating choice to commit.
  perform 1 from public.visits v where v.id=new.primary_visit_id for key share;
  if new.primary_visit_id is not null and exists(
    select 1 from private.withheld_context_ratings h where h.visit_id=new.primary_visit_id
  ) then
    new.includes_cafe_rating:=false;
    new.cafe_rating:=null;
    new.dimension_ids:='{}';
    new.descriptor_ids:='{}';
    if not new.includes_next_move then
      if tg_op='UPDATE' then
        raise exception 'rating not shared' using errcode='42501';
      end if;
      return null;
    end if;
  end if;
  return new;
end $$;
revoke all on function private.enforce_context_rating_choice_v1() from public,anon,authenticated;
create trigger enforce_context_rating_choice before insert or update on public.cafe_experience_public_projections
  for each row execute function private.enforce_context_rating_choice_v1();

create function public.get_visit_v3_feed_projections_v2(p_visit_ids uuid[])
returns table(visit_id uuid,sip_score numeric,context_score numeric,mugshot_score numeric,photo_fallback text,
    share_context_rating boolean)
language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=private.feed_actor_v1(false);
begin
  if cardinality(p_visit_ids)>100 then
    raise exception 'too many visit projections requested' using errcode='22023';
  end if;
  return query
    select r.visit_id,r.sip_score,r.context_score,r.mugshot_score,r.photo_fallback,
      case when r.user_id=actor then h.visit_id is null end
    from private.feed_reflection_scores_v2 r
    left join private.withheld_context_ratings h on h.visit_id=r.visit_id
    where r.visit_id=any(p_visit_ids) and private.can_view_visit_as(r.visit_id,actor);
end $$;

create function public.get_visit_v3_reflection_v2(p_visit_id uuid)
returns table (
  schema_version integer,visit_id uuid,sip_score numeric,context_score numeric,
  context_criteria jsonb,sip_raw_note text,context_raw_note text,raw_note_visibility text,
  photo_fallback text,home_make_again text,mugshot_score numeric,
  created_at timestamptz,updated_at timestamptz,share_context_rating boolean
)
language plpgsql stable security definer set search_path='' as $$
begin
  perform private.feed_actor_v1(false);
  return query
    select r.*,h.visit_id is null
    from public.get_visit_v3_reflection_v1(p_visit_id) r
    left join private.withheld_context_ratings h on h.visit_id=r.visit_id;
end $$;

create function public.upsert_visit_v3_reflection_v2(
  p_visit_id uuid,p_share_context_rating boolean,
  p_schema_version integer default 1,p_context_score numeric default null,
  p_context_criteria jsonb default '[]'::jsonb,p_sip_raw_note text default null,
  p_context_raw_note text default null,p_raw_note_visibility text default 'private',
  p_photo_fallback text default null,p_home_make_again text default null
)
returns table (
  schema_version integer,visit_id uuid,sip_score numeric,context_score numeric,
  context_criteria jsonb,sip_raw_note text,context_raw_note text,raw_note_visibility text,
  photo_fallback text,home_make_again text,mugshot_score numeric,
  created_at timestamptz,updated_at timestamptz,share_context_rating boolean
)
language plpgsql security definer set search_path='' as $$
declare actor uuid:=private.feed_actor_v1(false);
begin
  perform 1 from public.visits v where v.id=p_visit_id and v.user_id=actor for update;
  if not found then raise exception 'visit unavailable' using errcode='42501'; end if;
  if p_share_context_rating is null then
    raise exception 'rating audience required' using errcode='22023';
  end if;

  -- Install the choice before the existing upsert runs its screening trigger.
  -- Invalid input, rejection and any other failure roll back both writes.
  if p_share_context_rating then
    delete from private.withheld_context_ratings h where h.visit_id=p_visit_id;
  else
    insert into private.withheld_context_ratings(visit_id) values(p_visit_id) on conflict do nothing;
    delete from public.cafe_experience_public_projections p
      where p.primary_visit_id=p_visit_id and p.user_id=actor and not p.includes_next_move;
    update public.cafe_experience_public_projections p
      set includes_cafe_rating=false,cafe_rating=null,dimension_ids='{}',descriptor_ids='{}'
      where p.primary_visit_id=p_visit_id and p.user_id=actor and p.includes_next_move;
  end if;

  return query
    select r.*,p_share_context_rating from public.upsert_visit_v3_reflection_v1(
      p_visit_id,p_schema_version,p_context_score,p_context_criteria,p_sip_raw_note,
      p_context_raw_note,p_raw_note_visibility,p_photo_fallback,p_home_make_again) r;
end $$;

revoke all on function public.get_visit_v3_feed_projections_v2(uuid[]),
  public.get_visit_v3_reflection_v2(uuid),
  public.upsert_visit_v3_reflection_v2(uuid,boolean,integer,numeric,jsonb,text,text,text,text,text)
  from public,anon,authenticated;
grant execute on function public.get_visit_v3_feed_projections_v2(uuid[]),
  public.get_visit_v3_reflection_v2(uuid),
  public.upsert_visit_v3_reflection_v2(uuid,boolean,integer,numeric,jsonb,text,text,text,text,text)
  to authenticated;
commit;
