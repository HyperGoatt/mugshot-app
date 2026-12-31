-- Synthetic accounts only. Run with the repository's isolated fixture helpers.
begin;
create function pg_temp.link_actor(n int) returns void language plpgsql as $$
declare actor text := '00000000-0000-4000-8000-00000000010'||n;
begin
  perform set_config('request.jwt.claims',jsonb_build_object('sub',actor,'role','authenticated')::text,true);
  perform set_config('request.headers',jsonb_build_object('x-mugshot-account-id',actor)::text,true);
end $$;
create function pg_temp.check_link(ok boolean, label text) returns void language plpgsql as $$
begin if ok is not true then raise exception 'linked orders failed: %',label; end if; end $$;

select pg_temp.check_link(
  not has_function_privilege('anon','public.get_linked_orders_v1(uuid[])','execute')
  and not has_table_privilege('authenticated','private.linked_orders','select')
  and not has_table_privilege('authenticated','private.linked_order_invitations','insert'),
  'private relationships and authenticated functions'
);

create temporary table linked_people as
select i, ('00000000-0000-4000-8000-00000000010'||i)::uuid as uid,
       gen_random_uuid() as vid
from generate_series(1,4) i;
grant select on linked_people to authenticated;
delete from public.user_blocks where blocker_id in (select uid from linked_people)
  and blocked_id in (select uid from linked_people);
delete from public.friends where user_id in (select uid from linked_people)
  and friend_user_id in (select uid from linked_people);
insert into public.friends(user_id,friend_user_id)
select a.uid,b.uid from linked_people a cross join linked_people b
where a.i<>b.i and (a.i<4 and b.i<4 or a.i+b.i=5);
insert into public.visits(id,user_id,cafe_id,drink_type,caption,visibility,ratings,
    overall_score,context_type,category_scores,upload_state,created_at)
select vid,uid,(select id from public.cafes order by id limit 1),'Coffee','Synthetic order',
    'friends','{"Overall":4}',4,'Cafe','[]','complete',now()-i*interval '1 hour'
from linked_people;
select pg_temp.approve_shared_fixture('visit',vid) from linked_people;
create temporary table linked_invites(recipient uuid,id uuid,group_id uuid);
grant select,insert on linked_invites to authenticated;

-- Force the exceptional pending state. Current local text screening normally
-- admits a safe fixture inline. A retryable response must reveal only the
-- caller's own pending visit and preserve both post and operation identity.
update private.screening_jobs set state='pending'
  where subject_kind='visit' and subject_id in (select vid from linked_people);
set local role authenticated;
do $$
declare a uuid[]; v uuid[];
begin
  select array_agg(uid order by i),array_agg(vid order by i) into a,v from linked_people;
  perform pg_temp.link_actor(1);
  begin
    perform public.invite_linked_orders_v1(v[1],array[a[2],a[3]],v[2]);
    raise exception 'pending post issued invites';
  exception when sqlstate 'MS001' then null; end;
  begin
    perform public.invite_linked_orders_v1(v[2],array[a[3]]);
    raise exception 'disclosed somebody else’s pending visit';
  exception when insufficient_privilege then null; end;
  perform pg_temp.link_actor(2);
  begin
    perform public.invite_linked_orders_v1(v[2],array[a[3],a[4]]);
    raise exception 'pending post bypassed nonfriend check';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.check_link(not exists(select 1 from private.linked_order_receipts r
    join linked_people p on p.vid=r.visit_id)
  and not exists(select 1 from private.linked_orders m join linked_people p on p.vid=m.visit_id),
  'pending send consumes no receipt or membership');
update private.screening_jobs set state='approved'
  where subject_kind='visit' and subject_id in (select vid from linked_people where i=1);
set local role authenticated;
do $$
declare
  a uuid[]; v uuid[];
  state jsonb; token uuid; gid uuid;
begin
  select array_agg(uid order by i),array_agg(vid order by i) into a,v from linked_people;
  perform pg_temp.link_actor(1);
  perform set_config('request.headers','{}',true);
  begin
    perform public.get_linked_orders_v1(v);
    raise exception 'accepted an unpinned request';
  exception when insufficient_privilege then null; end;
  perform set_config('request.headers',jsonb_build_object('x-mugshot-account-id',a[2])::text,true);
  begin
    perform public.invite_linked_orders_v1(v[1],array[a[2]]);
    raise exception 'accepted a cross-account request';
  exception when insufficient_privilege then null; end;
  perform pg_temp.link_actor(1);
  begin
    perform public.invite_linked_orders_v1(v[2],array[a[3]]);
    raise exception 'invited on behalf of somebody else';
  exception when insufficient_privilege then null; end;
  begin
    perform public.get_linked_orders_v1(array_fill(v[1],array[501]));
    raise exception 'unbounded order read';
  exception when invalid_parameter_value then null; end;
  begin
    perform public.invite_linked_orders_v1(v[1],'{}');
    raise exception 'accepted empty invite';
  exception when invalid_parameter_value then null; end;
  perform public.invite_linked_orders_v1(v[1],array[a[2],a[3],a[2]],v[2]);
  state:=public.get_linked_orders_v1(v);
  perform pg_temp.check_link(jsonb_array_length(state->'invitations')=2
    and jsonb_array_length(state#>'{groups,0,visit_ids}')=1,'duplicate targets and pending owner');
  perform public.invite_linked_orders_v1(v[1],array[a[2],a[3]]);
  perform pg_temp.check_link(public.get_linked_orders_v1(v)=state,'repeat batch keeps tokens unchanged');
  insert into linked_invites select recipient_id,id,group_id
     from jsonb_to_recordset(state->'invitations') x(recipient_id uuid,id uuid,group_id uuid);
  select i.id,i.group_id into token,gid from linked_invites i where recipient=a[2];
  perform pg_temp.link_actor(4);
  perform public.dismiss_linked_order_v1(token);
  perform public.leave_linked_order_v1(v[1],gid);
  perform pg_temp.check_link(public.get_linked_orders_v1(v)='{"groups":[],"invitations":[]}'::jsonb,
     'unrelated viewer gets no pending state');
  begin
    perform public.accept_linked_order_v1(token,v[4]);
    raise exception 'forged acceptance';
  exception when insufficient_privilege then null; end;
  perform pg_temp.link_actor(2);
  perform pg_temp.check_link((public.get_linked_orders_v1('{}')#>>'{invitations,0,id}')::uuid=token,'recipient inbox');
  begin
    perform public.accept_linked_order_v1(token,v[2]);
    raise exception 'linked a pending candidate';
  exception when sqlstate 'MS001' then null; end;
  begin
    perform public.accept_linked_order_v1(gen_random_uuid(),v[2]);
    raise exception 'pending candidate hid a stale token';
  exception when insufficient_privilege then null; end;
  begin
    perform public.accept_linked_order_v1(token,v[3]);
    raise exception 'linked another account’s visit';
  exception when insufficient_privilege then null; end;
  begin
    perform public.invite_linked_orders_v1(v[2],array[a[3],a[4]]);
    raise exception 'invited a nonfriend';
  exception when insufficient_privilege then null; end;
  perform pg_temp.check_link(jsonb_array_length(public.get_linked_orders_v1(v)->'invitations')=1,
    'invalid batch is atomic');
end $$;

reset role;
update private.screening_jobs set state='pending'
  where subject_kind='visit' and subject_id=(select vid from linked_people where i=1);
set local role authenticated;
do $$ begin
  perform public.accept_linked_order_v1((select id from linked_invites where recipient=auth.uid()),
    (select vid from linked_people where i=2));
  raise exception 'disclosed pending sender or accepted an invisible invitation';
exception when insufficient_privilege then null; end $$;
reset role;
update private.screening_jobs j set state=case when p.i=2 then 'rejected' else 'approved' end
  from linked_people p where j.subject_kind='visit' and j.subject_id=p.vid;
set local role authenticated;
do $$ begin
  perform public.accept_linked_order_v1((select id from linked_invites where recipient=auth.uid()),
    (select vid from linked_people where i=2));
  raise exception 'linked a rejected candidate';
exception when insufficient_privilege then null; end $$;
reset role;
update private.screening_jobs set state='approved'
  where subject_kind='visit' and subject_id=(select vid from linked_people where i=2);
-- Wrong cafe and private alternatives must not consume the pending token.
set local request.jwt.claims='{}';
update public.visits set cafe_id=(select id from public.cafes order by id offset 1 limit 1)
  where id=(select vid from linked_people where i=2);
select pg_temp.approve_shared_fixture('visit',vid) from linked_people where i=2;
set local role authenticated;
select pg_temp.link_actor(2);
do $$ begin
  perform public.accept_linked_order_v1((select id from linked_invites where recipient=auth.uid()),
    (select vid from linked_people where i=2));
  raise exception 'linked across cafes';
exception when insufficient_privilege then null; end $$;
reset role;
set local request.jwt.claims='{}';
update public.visits set cafe_id=(select id from public.cafes order by id limit 1),visibility='private'
  where id=(select vid from linked_people where i=2);
set local role authenticated;
select pg_temp.link_actor(2);
do $$ begin
  perform public.accept_linked_order_v1((select id from linked_invites where recipient=auth.uid()),
    (select vid from linked_people where i=2));
  raise exception 'linked a private visit';
exception when insufficient_privilege then null; end $$;
reset role;
update public.visits set visibility='friends' where id=(select vid from linked_people where i=2);
select pg_temp.approve_shared_fixture('visit',vid) from linked_people where i=2;
set local role authenticated;
do $$
declare a uuid[]; v uuid[]; token uuid; gid uuid; state jsonb;
begin
  select array_agg(uid order by i),array_agg(vid order by i) into a,v from linked_people;
  select i.id,i.group_id into token,gid from linked_invites i where recipient=a[2];
  perform public.accept_linked_order_v1(token,v[2]);
  perform public.accept_linked_order_v1(token,v[2]);
  perform public.invite_linked_orders_v1(v[2],array[a[3]]);
  perform pg_temp.link_actor(3);
  state:=public.get_linked_orders_v1(v);
  perform pg_temp.check_link(jsonb_array_length(state->'invitations')=1,'one decision across senders');
  perform public.accept_linked_order_v1((state#>>'{invitations,0,id}')::uuid,v[3]);
  perform pg_temp.check_link(public.get_linked_orders_v1(array_fill(v[1],array[101]))=
    jsonb_build_object('groups',jsonb_build_array(jsonb_build_object('group_id',gid,'visit_ids',v[1:3])),
     'invitations','[]'::jsonb),'three distinct posts, no other fields or duplicate IDs');
  perform pg_temp.link_actor(4);
  perform pg_temp.check_link(public.get_linked_orders_v1(v)='{"groups":[],"invitations":[]}'::jsonb,
     'viewing just one post does not reveal a group');
  perform pg_temp.link_actor(1);
  perform public.invite_linked_orders_v1(v[1],array[a[4]],v[1]);
  token:=(public.get_linked_orders_v1('{}')#>>'{invitations,0,id}')::uuid;
  perform public.dismiss_linked_order_v1(token);
  perform public.invite_linked_orders_v1(v[1],array[a[4]],v[1]);
  perform pg_temp.check_link(public.get_linked_orders_v1('{}')->'invitations'='[]'::jsonb,
    'replay of a withdrawn publication cannot invite again');
  perform pg_temp.link_actor(4);
  begin
    perform public.accept_linked_order_v1(token,v[4]);
    raise exception 'used revoked invitation';
  exception when insufficient_privilege then null; end;
  perform pg_temp.link_actor(1);
  perform public.invite_linked_orders_v1(v[1],array[a[4]],v[4]);
  perform pg_temp.link_actor(4);
  token:=(public.get_linked_orders_v1('{}')#>>'{invitations,0,id}')::uuid;
  perform public.dismiss_linked_order_v1(token);
  perform public.dismiss_linked_order_v1(token);
  perform pg_temp.check_link(public.get_linked_orders_v1('{}')->'invitations'='[]'::jsonb,'decline');
  perform pg_temp.link_actor(1);
  perform public.invite_linked_orders_v1(v[1],array[a[4]],v[4]);
  perform pg_temp.check_link(public.get_linked_orders_v1('{}')->'invitations'='[]'::jsonb,
    'a declined invitation cannot return on a late sender retry');
  perform public.invite_linked_orders_v1(v[1],array[a[4]]);
  insert into linked_invites select a[4],(public.get_linked_orders_v1('{}')#>>'{invitations,0,id}')::uuid,gid;
end $$;

reset role;
update private.linked_order_invitations set expires_at=now()-interval '1 second'
  where recipient_id=(select uid from linked_people where i=4);
set local role authenticated;
select pg_temp.link_actor(4);
do $$ begin
  perform public.accept_linked_order_v1((select id from linked_invites where recipient=auth.uid()),
    (select vid from linked_people where i=4));
  raise exception 'used expired invitation';
exception when insufficient_privilege then null; end $$;
reset role;
insert into public.friends(user_id,friend_user_id)
select a.uid,b.uid from linked_people a cross join linked_people b where a.i+b.i=6 and a.i<>b.i;
set local role authenticated;
do $$
declare v uuid[]; gid uuid;
begin
  select array_agg(vid order by i) into v from linked_people;
  perform pg_temp.check_link(public.get_linked_orders_v1(array[v[3]])->'groups'='[]'::jsonb,
    'invisible anchor does not reveal a group');
  perform pg_temp.check_link(public.get_linked_orders_v1(v)#>'{groups,0,visit_ids}'=to_jsonb(v[1:2]),
    'partial viewer sees only two visible friends');
  perform pg_temp.link_actor(1);
  select group_id into gid from linked_invites limit 1;
  perform public.leave_linked_order_v1(v[1],gen_random_uuid());
  perform pg_temp.check_link(jsonb_array_length(public.get_linked_orders_v1(v)#>'{groups,0,visit_ids}')=3,
    'stale group cannot remove newer membership');
  perform public.leave_linked_order_v1(v[1],gid);
  perform public.leave_linked_order_v1(v[1],gid);
  perform pg_temp.check_link(public.get_linked_orders_v1(v)#>'{groups,0,visit_ids}'=to_jsonb(v[2:3]),
    'originator can leave while two remaining members stay linked');
end $$;
reset role;
select pg_temp.check_link(count(*)=4,'original posts preserved') from public.visits
  where id in (select vid from linked_people) and visibility='friends' and caption='Synthetic order';
insert into public.user_blocks(blocker_id,blocked_id)
select a.uid,b.uid from linked_people a cross join linked_people b where a.i=2 and b.i=3;
select pg_temp.check_link(not exists(select 1 from private.linked_orders where visit_id=
  (select vid from linked_people where i=2)), 'blocking severs link without changing posts');
set local role authenticated;
select pg_temp.link_actor(1);
select public.invite_linked_orders_v1((select vid from linked_people where i=1),
  array[(select uid from linked_people where i=4)]);
reset role;
delete from public.friends where user_id=(select uid from linked_people where i=1)
  and friend_user_id=(select uid from linked_people where i=4);
select pg_temp.check_link(not exists(select 1 from private.linked_order_invitations
  where source_visit_id=(select vid from linked_people where i=1)), 'unfriend cancels pending');
update public.visits set visibility='private' where id=(select vid from linked_people where i=1);
select pg_temp.check_link(not exists(select 1 from private.linked_orders where visit_id=
  (select vid from linked_people where i=1)), 'privatizing detaches');
delete from public.visits where id=(select vid from linked_people where i=3);
select pg_temp.check_link(not exists(select 1 from private.linked_orders where visit_id=
  (select vid from linked_people where i=3)), 'visit deletion detaches');
rollback;
