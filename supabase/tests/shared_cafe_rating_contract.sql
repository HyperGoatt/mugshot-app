-- Existing clients and new Feed cards must agree on a withheld cafe rating.
begin;
create temp table rating_target as select gen_random_uuid() vid,
  '00000000-0000-4000-8000-000000000101'::uuid owner_id,
  '00000000-0000-4000-8000-000000000102'::uuid viewer_id;
grant select on rating_target to authenticated,anon;
insert into public.visits(id,user_id,cafe_id,drink_type,caption,visibility,ratings,
    overall_score,context_type,category_scores,upload_state)
select vid,owner_id,(select id from public.cafes order by id limit 1),'Coffee','Fixture rating',
       'everyone','{"Overall":4}',4,'Cafe','[]','complete' from rating_target;
-- An older publisher already shared a session summary for the same visit.
-- Include an independent Next Move so filtering cannot simply drop the row.
insert into public.cafe_sessions(id,user_id,cafe_id,primary_visit_id,status,visibility,ended_at)
select v.id,v.user_id,v.cafe_id,v.id,'complete',v.visibility,now()
from public.visits v join rating_target t on v.id=t.vid;
update public.visits v set cafe_session_id=v.id,cafe_session_order=0,cafe_session_role='primary'
where v.id=(select vid from rating_target);
insert into public.cafe_experience_snapshots(
  session_id,snapshot_id,user_id,cafe_id,schema_version,bundle_id,bundle_content_version,
  depth,cafe_rating,responses,next_move,snapshot_payload,payload_hash,created_at)
select v.id,v.id,v.user_id,v.cafe_id,1,'fixture','1','quick',3,'[]','not_sure_yet',
  jsonb_build_object('id',v.id,'sessionID',v.id,'ownerUserID',v.user_id,'cafeID',v.cafe_id,
    'schemaVersion',1,'depth','quick','cafeRating',3,'visitContext','{}'::jsonb,'observations','[]'::jsonb),
  repeat('0',64),now()
from public.visits v join rating_target t on v.id=t.vid;
insert into public.cafe_experience_public_projections(
  session_id,snapshot_id,user_id,cafe_id,primary_visit_id,includes_cafe_rating,cafe_rating,
  includes_next_move,next_move,dimension_ids)
select v.id,v.id,v.user_id,v.cafe_id,v.id,true,3,true,'not_sure_yet','{atmosphere}'
from public.visits v join rating_target t on v.id=t.vid;
set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object(
  'sub',owner_id,'role','authenticated')::text,true) from rating_target;
do $$
declare
  v uuid := (select vid from rating_target);
  criteria jsonb := jsonb_build_array(jsonb_build_object(
    'id',gen_random_uuid(),'name','SECRET CRITERION','score',3,'weight',1.5,'sortOrder',0));
  result record;
begin
  select * into result from public.upsert_visit_v3_reflection_v2(v,false,1,3,criteria,
    'Shared sip writing','Shared cafe writing','everyone');
  if result.share_context_rating is distinct from false or result.context_score<>3
      or result.mugshot_score<>3.5 or result.context_criteria<>criteria then
    raise exception 'owner write lost a private score';
  end if;
  select * into result from public.get_visit_v3_feed_projections_v2(array[v]);
  if result.share_context_rating is distinct from false or result.context_score<>3 then
    raise exception 'owner lost visibility setting or private rating'; end if;
  -- A retry from an older build must never widen the owner’s choice.
  perform public.upsert_visit_v3_reflection_v1(v,1,3,criteria,
    'Shared sip writing','Shared cafe writing','everyone');
  select * into result from public.get_visit_v3_reflection_v2(v);
  if result.share_context_rating is distinct from false or result.context_score<>3 or result.context_criteria<>criteria then
    raise exception 'legacy writer widened audience or removed owner information';
  end if;
end $$;
reset role;
select pg_temp.approve_shared_fixture('visit',vid) from rating_target;
do $$ begin
  if not exists(select 1 from public.cafe_experience_public_projections
      where session_id=(select vid from rating_target) and cafe_rating is null
        and not includes_cafe_rating and cardinality(dimension_ids)=0 and includes_next_move) then
    raise exception 'old summary retained hidden rating or lost Next Move';
  end if;
  update public.cafe_experience_public_projections set includes_cafe_rating=true,cafe_rating=3
    where session_id=(select vid from rating_target);
  if exists(select 1 from public.cafe_experience_public_projections
      where session_id=(select vid from rating_target) and cafe_rating is not null) then
    raise exception 'legacy session retry restored a hidden score';
  end if;
  if private.canonical_post_screening_text_v1((select vid from rating_target)) like '%SECRET CRITERION%' then
    raise exception 'private criteria leaked to shared screening';
  end if;
end $$;
set local role anon;
set local request.jwt.claims='{"role":"anon"}';
do $$
declare canonical jsonb := public.get_canonical_post_v1((select vid from rating_target));
begin
  if canonical#>>'{journal_note,context_score}' is not null
      or canonical#>'{journal_note,criteria}' is distinct from '[]'::jsonb
      or (canonical#>>'{journal_note,mugshot_score}')::numeric is distinct from 4 then
    raise exception 'anonymous canonical projection leaked or missing';
  end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object(
  'sub',viewer_id,'role','authenticated')::text,true) from rating_target;
do $$
declare v uuid := (select vid from rating_target); result record; canonical jsonb;
begin
  if exists (select 1 from public.visit_v3_reflections r where r.visit_id=v) then
    raise exception 'direct row exposure';
  end if;
  begin
    perform public.upsert_visit_v3_reflection_v2(v,true);
    raise exception 'unauthorized publication';
  exception when insufficient_privilege then null; end;
  select * into result from public.get_visit_v3_reflection_v2(v);
  if result.share_context_rating is distinct from false or result.context_score is not null
      or result.context_criteria<>'[]'::jsonb or result.context_raw_note<>'Shared cafe writing'
      or result.mugshot_score<>4 then raise exception 'hidden detail score leaked or note missing'; end if;
  select * into result from public.get_visit_v3_reflection_v1(v);
  if not found or result.context_score is not null or result.context_criteria<>'[]'::jsonb
      or result.mugshot_score<>4 then raise exception 'legacy detail leaked'; end if;
  select * into result from public.get_visit_v3_feed_projections_v2(array[v,v]);
  if not found or result.share_context_rating is not null or result.context_score is not null or result.sip_score<>4 or result.mugshot_score<>4 then
    raise exception 'feed score leaked';
  end if;
  if (select mugshot_score from public.get_visit_v3_feed_projections_v1(array[v])) is distinct from 4 then
    raise exception 'legacy aggregate exposed';
  end if;
  canonical:=public.get_canonical_post_v1(v);
  if canonical#>>'{journal_note,context_score}' is not null
      or canonical#>'{journal_note,criteria}' is distinct from '[]'::jsonb
      or (canonical#>>'{journal_note,mugshot_score}')::numeric<>4 then
    raise exception 'canonical projection leaked';
  end if;
end $$;
select set_config('request.jwt.claims',jsonb_build_object(
  'sub',owner_id,'role','authenticated')::text,true) from rating_target;
select public.upsert_visit_v3_reflection_v2(vid,true,1,4.5,'[]','Owner only','Owner only','private')
  from rating_target;
reset role;
select pg_temp.approve_shared_fixture('visit',vid) from rating_target;
set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object(
  'sub',viewer_id,'role','authenticated')::text,true) from rating_target;
do $$
declare v uuid := (select vid from rating_target); result record;
begin
  select * into result from public.get_visit_v3_reflection_v2(v);
  if result.share_context_rating is distinct from true or result.context_score<>4.5
      or result.mugshot_score<>4.3 or result.sip_raw_note is not null or result.context_raw_note is not null
      then raise exception 'rating and writing audiences crossed'; end if;
  if (select context_score from public.get_visit_v3_feed_projections_v2(array[v])) is distinct from 4.5 then
    raise exception 'explicitly shared score missing';
  end if;
end $$;
rollback;
