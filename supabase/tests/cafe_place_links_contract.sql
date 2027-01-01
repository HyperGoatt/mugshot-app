begin;

-- Refreshing one provider must not erase the other's persisted ID.
insert into public.cafes(id,name,address,latitude,longitude,apple_maps_place_id,google_place_id)
values ('00000000-0000-4000-8000-000000009801','Synthetic Java','1 Test Street',1,2,'ITest9801','GTest9801');

set local role service_role;
do $$
declare
  actor uuid := '00000000-0000-4000-8000-000000000101';
  snapshot jsonb := '{"name":"Synthetic Java","address":"1 Test Street","latitude":1,"longitude":2}';
  result jsonb;
begin
  result := public.accept_verified_cafe_v1(actor,'apple','ITest9801',snapshot);
  if result->>'google_place_id' is distinct from 'GTest9801' then
    raise exception 'Apple refresh removed the stored Google ID';
  end if;
  result := public.accept_verified_cafe_v1(actor,'google','GTest9801',snapshot);
  if result->>'apple_maps_place_id' is distinct from 'ITest9801' then
    raise exception 'Google refresh removed the stored Apple ID';
  end if;
end $$;
reset role;

create function pg_temp.link_check(ok boolean, message text)
returns void language plpgsql as $$
begin
  if ok is not true then raise exception '%',message; end if;
end $$;

-- Anonymous and normal clients have no administrative or table access.
select pg_temp.link_check(
  not has_function_privilege('anon','public.get_cafe_place_link_v1(uuid,text)','execute')
  and not has_function_privilege('anon','public.propose_cafe_place_link_v1(uuid,text,text)','execute')
  and not has_function_privilege('anon','public.report_cafe_place_link_v1(uuid,text,text)','execute')
  and not has_function_privilege('authenticated','public.stage_cafe_place_link_v1(uuid,text,text)','execute')
  and not has_function_privilege('authenticated','public.review_cafe_place_link_v1(uuid,boolean)','execute')
  and not has_function_privilege('authenticated','private.visible_cafe_place_link_v1(uuid,uuid,text)','execute')
  and not has_table_privilege('authenticated','private.cafe_place_links','select,insert,update,delete')
  and not has_table_privilege('authenticated','private.cafe_place_reports','select,insert,update,delete')
  and not has_table_privilege('authenticated','private.cafe_place_suggestions','select,insert,update,delete'),
  'link permissions too broad');

set local request.jwt.claim.sub='00000000-0000-4000-8000-000000000101';
set local request.headers='{"x-mugshot-account-id":"00000000-0000-4000-8000-000000000102"}';
set local role authenticated;
do $$
begin
  begin
    perform public.get_cafe_place_link_v1(null,'ITest9801');
    raise exception 'account switch allowed';
  exception when insufficient_privilege then null; end;
  begin
    perform public.report_cafe_place_link_v1(null,'ITest9801','GTest9801');
    raise exception 'report crossed accounts';
  exception when insufficient_privilege then null; end;
  begin
    perform public.propose_cafe_place_link_v1(null,'ITest9801','GTest9801');
    raise exception 'suggestion crossed accounts';
  exception when insufficient_privilege then null; end;
end $$;
set local request.headers='{"x-mugshot-account-id":"00000000-0000-4000-8000-000000000101"}';
insert into public.cafes(id,name,address,latitude,longitude,apple_maps_place_id)
values ('00000000-0000-4000-8000-000000009802','Private location','2 Test Street',1.1,2.1,'ITest9802');
insert into public.cafes(id,name,address,latitude,longitude,apple_maps_place_id,google_place_id)
values ('00000000-0000-4000-8000-000000009808','Submitted location','8 Test Street',8,8,'ITest9808','ArbitraryClientID');
select pg_temp.link_check(public.get_cafe_place_link_v1(null,'ITest9801')='{"google_id":null}',
  'legacy ID trusted without review');
select pg_temp.link_check(not public.propose_cafe_place_link_v1(null,null,'GTest9801')
  and not public.propose_cafe_place_link_v1(null,'ITest9801','private note')
  and not public.propose_cafe_place_link_v1(null,'ITest9801',repeat('x',513))
  and not public.propose_cafe_place_link_v1('00000000-0000-4000-8000-000000009802','WrongApple','GTest9802'),
  'unusable or conflicting suggestion admitted');
select pg_temp.link_check(public.propose_cafe_place_link_v1(null,'ITest9801','GTest9801'),'suggestion rejected');
select pg_temp.link_check(public.propose_cafe_place_link_v1(null,'ITest9801','GTest9801'),'duplicate suggestion failed');
select pg_temp.link_check(public.get_cafe_place_link_v1(null,'ITest9801')='{"google_id":null}',
  'suggestion auto-approved');
do $$
begin
  for n in 2..10 loop
    perform pg_temp.link_check(public.propose_cafe_place_link_v1(null,'ITest9801','GProposal'||n),'quota consumed by retry');
  end loop;
  perform pg_temp.link_check(not public.propose_cafe_place_link_v1(null,'ITest9803','GQuota'),'quota bypass');
  perform pg_temp.link_check(public.propose_cafe_place_link_v1(null,'ITest9801','GProposal10'),'retry at quota failed');
end $$;
reset role;
select pg_temp.link_check((select count(*)=1 from private.cafe_place_suggestions
  where apple_id='ITest9801' and superseded_at is null),'more than one current suggestion');
select pg_temp.link_check(not exists(select 1 from private.cafe_place_links where apple_id='ITest9801'),
  'proposal entered server staging');

set local role service_role;
do $$
declare first_id uuid; other_id uuid;
begin
  first_id := public.stage_cafe_place_link_v1(null,'ITest9801','GTest9801');
  perform pg_temp.link_check(first_id=public.stage_cafe_place_link_v1('00000000-0000-4000-8000-000000009801',null,'GTest9801'),
    'staging retry created a duplicate');
  other_id := public.stage_cafe_place_link_v1(null,'IOther','GTest9801');
  perform pg_temp.link_check(not public.review_cafe_place_link_v1(other_id,true),'claimed an existing Google ID');
  perform public.stage_cafe_place_link_v1(null,'ITest9802','GTest9802');
  perform public.stage_cafe_place_link_v1(null,'ITest9803','GTest9803');
  perform public.stage_cafe_place_link_v1(null,'ITest9804','GTest9804');
end $$;
reset role;

set local role authenticated;
select pg_temp.link_check(public.get_cafe_place_link_v1(null,'ITest9801')='{"google_id":null}'
  and public.get_cafe_place_link_v1(null,'ITest9803')='{"google_id":null}',
  'pending link exposed');
reset role;

select pg_temp.link_check(public.review_cafe_place_link_v1(id,true),'review failed')
  from private.cafe_place_links where apple_id in ('ITest9801','ITest9802','ITest9803');
select pg_temp.link_check(public.review_cafe_place_link_v1(id,true),'review retry failed')
  from private.cafe_place_links where apple_id='ITest9801';
select pg_temp.link_check(not exists(select 1 from public.cafes where apple_maps_place_id='ITest9803'),
  'standalone provider pair manufactured a cafe');
select pg_temp.link_check(public.review_cafe_place_link_v1(id,false),'rejection failed')
  from private.cafe_place_links where apple_id='ITest9804';
select pg_temp.link_check(not public.review_cafe_place_link_v1(id,true),'replayed rejected candidate')
  from private.cafe_place_links where apple_id='ITest9804';
-- Rechecking the provider at the same address must not withdraw a valid link.
select public.accept_verified_cafe_v1('00000000-0000-4000-8000-000000000101','apple','ITest9801',
  '{"name":"Synthetic Java","address":"1 Test Street","latitude":1,"longitude":2}');

set local role authenticated;
select pg_temp.link_check(public.get_cafe_place_link_v1('00000000-0000-4000-8000-000000009801',null)
    ='{"google_id":"GTest9801"}'
  and public.get_cafe_place_link_v1(null,'ITest9803')='{"google_id":"GTest9803"}'
  and public.get_cafe_place_link_v1(null,'ITest9802')='{"google_id":"GTest9802"}'
  and public.get_cafe_place_link_v1('00000000-0000-4000-8000-000000009801','ITest9802')='{"google_id":null}'
  and public.get_cafe_place_link_v1(null,null)='{"google_id":null}',
  'identity or scope mismatch');
select pg_temp.link_check(not public.report_cafe_place_link_v1(null,'ITest9801','WrongGoogle'),
  'wrong ID accepted as a report');
select pg_temp.link_check(public.report_cafe_place_link_v1(null,'ITest9801','GTest9801'),'report failed');
select pg_temp.link_check(public.report_cafe_place_link_v1(null,'ITest9801','GTest9801'),'report retry failed');
select pg_temp.link_check(public.get_cafe_place_link_v1(null,'ITest9801')='{"google_id":null}',
  'reported link still visible to reporter');
reset role;
select pg_temp.link_check((select count(*)=1 from private.cafe_place_reports r
  join private.cafe_place_links l on r.link_id=l.id where apple_id='ITest9801'),'duplicate report rows');

set local request.jwt.claim.sub='00000000-0000-4000-8000-000000000102';
set local request.headers='{"x-mugshot-account-id":"00000000-0000-4000-8000-000000000102"}';
set local role authenticated;
select pg_temp.link_check(public.get_cafe_place_link_v1(null,'ITest9801')='{"google_id":"GTest9801"}',
  'one report changed the global mapping');
select pg_temp.link_check(public.get_cafe_place_link_v1(null,'ITest9802')='{"google_id":null}'
  and public.get_cafe_place_link_v1('00000000-0000-4000-8000-000000009802',null)='{"google_id":null}'
  and not public.report_cafe_place_link_v1(null,'ITest9802','GTest9802')
  and not public.propose_cafe_place_link_v1('00000000-0000-4000-8000-000000009802',null,'GTest9802'),
  'hidden cafe exposed through exact ID or action');
reset role;
set local request.jwt.claim.sub='';
set local request.headers='{}';

-- Cross-provider retries cannot turn hidden client data into public data.
set local role service_role;
do $$
begin
  begin
    perform public.accept_verified_cafe_v1('00000000-0000-4000-8000-000000000102','google','GTest9802',
      '{"name":"Private location","address":"2 Test Street","latitude":1.1,"longitude":2.1}');
    raise exception 'hidden cafe disclosed by second provider';
  exception when insufficient_privilege then null; end;
  perform pg_temp.link_check(
    public.accept_verified_cafe_v1('00000000-0000-4000-8000-000000000101','apple','ITest9808',
      '{"name":"Submitted location","address":"8 Test Street","latitude":8,"longitude":8}')->>'google_place_id'
    is null,'client-controlled peer ID became public');
end $$;
reset role;

-- Attach an external pair on a later Apple verification without writing
-- the Google ID into the public catalog.
do $$
declare created jsonb;
begin
  created:=public.accept_verified_cafe_v1('00000000-0000-4000-8000-000000000101','apple','ITest9803',
    '{"name":"External cafe","address":"3 Test Street","latitude":3,"longitude":3}');
  perform pg_temp.link_check((created->>'google_place_id') is null and exists(
    select 1 from private.cafe_place_links where cafe_id=(created->>'id')::uuid
      and apple_id='ITest9803' and state='verified'),'external link not bound to verified cafe');
  perform pg_temp.link_check(
    public.accept_verified_cafe_v1('00000000-0000-4000-8000-000000000101','google','GTest9803',
      '{"name":"External Cafe","address":"3 Test St","latitude":3.00001,"longitude":3}') ->>'id'
      = created->>'id','the other provider duplicated a verified storefront');
end $$;

-- An actor who flagged the pairing must not be silently routed through
-- it on a subsequent second-provider admission.
set local request.jwt.claim.sub='00000000-0000-4000-8000-000000000101';
set local request.headers='{"x-mugshot-account-id":"00000000-0000-4000-8000-000000000101"}';
set local role authenticated;
select pg_temp.link_check(public.report_cafe_place_link_v1(null,'ITest9803','GTest9803'),'external report failed');
reset role;
set local request.jwt.claim.sub='';
set local request.headers='{}';
set local role service_role;
do $$ begin
  begin
    perform public.accept_verified_cafe_v1('00000000-0000-4000-8000-000000000101','google','GTest9803',
      '{"name":"External cafe","address":"3 Test Street","latitude":3,"longitude":3}');
    raise exception 'reported match silently reused for provider admission';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

-- Google-first binding uses the same pair even though the public Apple
-- column remains null. Restaging the exact pair is idempotent.
do $$
declare first_id uuid; created jsonb;
begin
  first_id:=public.stage_cafe_place_link_v1(null,'ITest9809','GTest9809');
  perform pg_temp.link_check(public.review_cafe_place_link_v1(first_id,true),'approval failed');
  created:=public.accept_verified_cafe_v1('00000000-0000-4000-8000-000000000101','google','GTest9809',
    '{"name":"Another cafe","address":"9 Test Street","latitude":9,"longitude":9}');
  perform pg_temp.link_check((created->>'apple_maps_place_id') is null
    and exists(select 1 from private.cafe_place_links where id=first_id and cafe_id=(created->>'id')::uuid),
    'Google-first verification did not bind the external pair');
  perform pg_temp.link_check(public.stage_cafe_place_link_v1(null,'ITest9809','GTest9809')=first_id,
    'restaging Google-first approval created a duplicate');
end $$;

do $$
declare first_id uuid; rival uuid; aged uuid;
begin
  first_id:=public.stage_cafe_place_link_v1(null,'ITest9805','GTest9805');
  rival:=public.stage_cafe_place_link_v1(null,'ITest9806','GTest9805');
  perform pg_temp.link_check(public.review_cafe_place_link_v1(first_id,true),'independent review failed');
  perform pg_temp.link_check(not public.review_cafe_place_link_v1(rival,true),'stale competing approval won');
  rival:=public.stage_cafe_place_link_v1(null,'ITest9805','GTest9806');
  perform pg_temp.link_check(not public.review_cafe_place_link_v1(rival,true),'Apple ID collision');
  aged:=public.stage_cafe_place_link_v1(null,'ITest9807','GTest9807');
  update private.cafe_place_links set created_at=now()-interval '31 days' where id=aged;
  perform pg_temp.link_check(not public.review_cafe_place_link_v1(aged,true),'expired candidate approved');
  update private.cafe_place_links set reviewed_at=now()-interval '13 months' where id=first_id;
  perform pg_temp.link_check(not public.review_cafe_place_link_v1(first_id,true),'old review renewed by replay');
end $$;

update public.cafes set address='Different branch' where apple_maps_place_id='ITest9801';
select pg_temp.link_check(exists(select 1 from private.cafe_place_links where apple_id='ITest9801' and state='held'),
  'address changed but link remained active');
set local request.jwt.claim.sub='00000000-0000-4000-8000-000000000102';
set local request.headers='{"x-mugshot-account-id":"00000000-0000-4000-8000-000000000102"}';
set local role authenticated;
select pg_temp.link_check(public.get_cafe_place_link_v1(null,'ITest9805')='{"google_id":null}',
  'expired link still visible');
reset role;

-- Re-review requires a new decision, not replaying a stale one.
do $$
declare fresh uuid;
begin
  fresh:=public.stage_cafe_place_link_v1(null,'ITest9805','GTest9805');
  perform pg_temp.link_check(public.review_cafe_place_link_v1(fresh,true),'expired pair could not be reverified');
  fresh:=public.stage_cafe_place_link_v1(null,'ITest9808','GTest9808');
  update public.cafes set name='A different cafe' where apple_maps_place_id='ITest9808';
  update public.cafes set name='Submitted location' where apple_maps_place_id='ITest9808';
  perform pg_temp.link_check(not public.review_cafe_place_link_v1(fresh,true),'stale candidate accepted after edit');
end $$;
set local request.jwt.claim.sub='00000000-0000-4000-8000-000000009999';
set local request.headers='{"x-mugshot-account-id":"00000000-0000-4000-8000-000000009999"}';
set local role authenticated;
do $$ begin
  begin
    perform public.get_cafe_place_link_v1(null,'ITest9805');
    raise exception 'inactive user obtained a link';
  exception when invalid_authorization_specification then null; end;
end $$;
reset role;

select 'cafe_place_links_contract_passed' as result;
rollback;
