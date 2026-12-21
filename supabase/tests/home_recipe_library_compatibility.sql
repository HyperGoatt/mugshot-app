-- Disposable test database only. The two synthetic accounts, receipts and
-- private notes are always rolled back together.
begin;
do $$
begin
  if has_function_privilege('anon', 'public.save_home_workspace_v2(bigint,uuid,jsonb,uuid)', 'execute')
    or not has_function_privilege('authenticated', 'public.save_home_workspace_v2(bigint,uuid,jsonb,uuid)', 'execute')
    or has_function_privilege('anon', 'public.home_recipe_library_ready_v1(uuid)', 'execute')
    or has_function_privilege('authenticated', 'private.preserve_home_recipe_library_v1()', 'execute')
    or has_table_privilege('authenticated','public.home_recipe_workspaces','update') then
    raise exception 'Unexpected Home access';
  end if;
end;
$$;

insert into auth.users(id) values
  ('ab6618dd-fe54-47df-8715-5d2c69373090'),
  ('d37757e4-4eb6-4421-9e3e-00e51967c523');
set local role authenticated;
set local request.jwt.claim.sub = 'ab6618dd-fe54-47df-8715-5d2c69373090';
do $$
declare
  owner_id uuid := auth.uid();
  other_id uuid := 'd37757e4-4eb6-4421-9e3e-00e51967c523';
  operation uuid := gen_random_uuid();
  document jsonb := '{
    "schemaVersion": 1, "recipes": [],
    "collection": {"receipts": {}, "covers": {}, "setups": {}, "pendingDefaults": [],
                   "pin": {"attempt":"E8D9EE40-0000-4000-8000-000000000001"}},
    "attempts": [
      {"id":"E8D9EE40-0000-4000-8000-000000000001","caption":"Keep this"},
      {"id":"E8D9EE40-0000-4000-8000-000000000002","caption":"Remove this"}
    ]}';
  response jsonb;
  legacy jsonb;
begin
  if public.home_recipe_library_ready_v1(owner_id) is not true
    or public.home_recipe_library_ready_v1(other_id) is not false then
    raise exception 'Invalid Home media preflight';
  end if;
  response := public.save_home_workspace_v2(0, operation, document, owner_id);
  if response->>'revision' <> '1'
    or public.save_home_workspace_v2(0, operation, document, owner_id) <> response then
    raise exception 'Repeat operation changed a saved recipe';
  end if;
  begin
    perform public.save_home_workspace_v2(0, gen_random_uuid(), document, owner_id);
    raise exception 'Stale revision should fail';
  exception when sqlstate 'PT409' then null;
  end;
  begin
    perform public.save_home_workspace_v2(0, gen_random_uuid(), document, other_id);
    raise exception 'Another account should fail';
  exception when insufficient_privilege then null;
  end;
  legacy := jsonb_set(document - 'collection', '{attempts}',
    '[{"id":"E8D9EE40-0000-4000-8000-000000000003"},
      {"id":"e8d9ee40-0000-4000-8000-000000000001","name":"Tea"}]');
  response := public.save_home_workspace_v1(1, gen_random_uuid(), legacy, owner_id);
  if response->>'revision' <> '2'
    or response#>'{document,collection}' is distinct from document->'collection'
    or response#>'{document,attempts}' is distinct from
      jsonb_set(legacy->'attempts', '{1,caption}', '"Keep this"') then
    raise exception 'Older app lost private metadata or restored a deleted sip';
  end if;
  -- An explicit clear from a current client wins.
  document := jsonb_set(legacy, '{collection}', (document->'collection') - 'pin');
  response := public.save_home_workspace_v2(2, gen_random_uuid(), document, owner_id);
  if response->'document' is distinct from document or public.get_home_workspace_v1(owner_id) <> response then
    raise exception 'Cleared pin or caption came back';
  end if;
end;
$$;
set local request.jwt.claim.sub = 'd37757e4-4eb6-4421-9e3e-00e51967c523';
do $$
begin
  if exists (select from public.home_recipe_workspaces where user_id = 'ab6618dd-fe54-47df-8715-5d2c69373090') then
    raise exception 'Private library crossed accounts';
  end if;
end;
$$;
rollback;
