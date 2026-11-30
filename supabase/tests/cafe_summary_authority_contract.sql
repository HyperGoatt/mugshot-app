-- Read-only contract: run against a disposable replay, never routine production.
-- The focused PGlite fixture also checks owner/friend/stranger/blocked rows.
begin;
do $$
declare resolver pg_proc%rowtype; definition text;
begin
  select * into strict resolver from pg_proc
  where oid='public.resolve_cafe_summary(text,double precision,double precision,text)'::regprocedure;
  definition:=pg_get_functiondef(resolver.oid);
  if not resolver.prosecdef or resolver.provolatile<>'s'
    or not coalesce(resolver.proconfig,'{}'::text[]) @> array['search_path=""'] then
    raise exception 'cafe summary must use stable definer authority with an empty search path';
  end if;
  if definition not like '%private.can_read_cafe_catalog_as(c.id,i.viewer)%'
    or definition not like '%private.can_view_visit_as(candidate_visit.id, i.viewer)%'
    or definition not like '%private.can_view_visit_as(visit.id, i.viewer)%' then
    raise exception 'cafe summary lost its catalog gate or one of its two viewer filters';
  end if;
  if not has_function_privilege('authenticated',resolver.oid,'execute')
    or has_function_privilege('anon',resolver.oid,'execute') then
    raise exception 'cafe summary public RPC grants changed';
  end if;
  if has_schema_privilege('authenticated','private','usage')
    or has_function_privilege('authenticated','private.can_read_cafe_catalog_as(uuid,uuid)','execute')
    or has_function_privilege('authenticated','private.can_view_visit_as(uuid,uuid)','execute') then
    raise exception 'cafe summary repair must not open private helpers to callers';
  end if;
end $$;
set local request.jwt.claim.sub='';
set local request.jwt.claims='{"role":"authenticated"}';
set local role authenticated;
do $$
begin
  if exists(select 1 from public.resolve_cafe_summary('')) then
    raise exception 'an authenticated role without a subject must have no cafe summary';
  end if;
end $$;
reset role;
set local role anon;
do $$
begin
  begin
    perform * from public.resolve_cafe_summary('');
    raise exception 'anonymous cafe summary execution was admitted';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
rollback;
