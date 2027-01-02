-- Disposable fixture only. All changes, including accounts, are rolled back.
begin;
do $$
begin
  if has_function_privilege('anon', 'private.preserve_home_activity_v1(jsonb,jsonb,text)', 'execute')
    or has_function_privilege('authenticated', 'private.preserve_home_activity_v1(jsonb,jsonb,text)', 'execute')
    or has_function_privilege('anon', 'public.save_home_workspace_v1(bigint,uuid,jsonb,uuid)', 'execute')
    or not has_function_privilege('authenticated', 'public.save_home_workspace_v1(bigint,uuid,jsonb,uuid)', 'execute') then
    raise exception 'Unexpected activity writer permissions';
  end if;
end;
$$;
insert into auth.users(id) values
  ('d61d0471-44c8-4075-a211-3484b3ff1381'),
  ('dd5892eb-15b8-4fa5-aadb-1f7378d5ab25');
set local role authenticated;
set local request.jwt.claim.sub = 'd61d0471-44c8-4075-a211-3484b3ff1381';
do $$
declare
  owner_id uuid := auth.uid();
  operation uuid := gen_random_uuid();
  initial jsonb := '{
    "schemaVersion":1,
    "collection":{
      "supportsRecipeActivity":true,
      "receipts":{}, "covers":{}, "pendingDefaults":[],
      "setups":{"espresso":{"equipment":[],"targets":{"dose":18},"technique":"Bloom"}},
      "pin":{"attempt":"B52E6BE3-B56E-4875-B730-000000000001"},
      "nextUp":"FBEE8E5A-E00A-4C9F-ABB5-000000000001",
      "favoriteIDs":["FBEE8E5A-E00A-4C9F-ABB5-000000000001"],
      "recipeFolders":[{"id":"15F9A08A-39C7-4761-B820-000000000001","name":"Weekend","members":[]}],
      "componentHistory":[{"id":"BA7CAF50-547D-45A0-8483-000000000001","note":"For me"}]
    },
    "recipes":[{
      "id":"FBEE8E5A-E00A-4C9F-ABB5-000000000001",
      "versions":[{"id":"720EA27E-E76B-4B5A-BB78-000000000001","number":1,
         "content":{"name":"Latte","ingredients":[],"steps":[
            {"id":"30027325-2BF9-498D-B44E-000000000001","instruction":"Pour"}
         ]}}]
    },{
      "id":"FBEE8E5A-E00A-4C9F-ABB5-000000000002",
      "versions":[{"id":"720EA27E-E76B-4B5A-BB78-000000000002","number":1,
         "content":{"name":"Directions","ingredients":[]}}],
      "isArchived":true,"isPostEdition":true,
      "editionForDraft":"B52E6BE3-B56E-4875-B730-000000000001","editionAudience":"friends"
    }],
    "attempts":[
      {"id":"B52E6BE3-B56E-4875-B730-000000000001","caption":"Keep this",
       "coverPhoto":"cover.jpg","photoNames":["cover.jpg"],
       "componentBatches":["B49F6B9B-14AC-4868-9CF2-000000000001","BA7CAF50-547D-45A0-8483-000000000001"]},
      {"id":"B52E6BE3-B56E-4875-B730-000000000002","caption":"Delete this","coverPhoto":"removed.jpg"}
    ]}';
  legacy jsonb;
  refreshed jsonb;
  response jsonb;
  linked jsonb;
begin
  perform public.save_home_workspace_v2(0, gen_random_uuid(), initial, owner_id);
  -- The old library writer still sends collection. Honor changes to fields
  -- it understands, preserve newer ones, never reinsert deleted rows.
  legacy := jsonb_set(initial, '{collection}', '{
    "receipts":{}, "covers":{}, "pendingDefaults":[],
    "setups":{"espresso":{"equipment":[{"role":"grinder"}]}}
  }');
  legacy := jsonb_set(legacy, '{attempts}', '[
    {"id":"B52E6BE3-B56E-4875-B730-000000000003"},
    {"id":"b52e6be3-b56e-4875-b730-000000000001","caption":"Updated","photoNames":["cover.jpg"]}
  ]');
  legacy := legacy #- '{recipes,1,isPostEdition}' #- '{recipes,1,editionForDraft}' #- '{recipes,1,editionAudience}';
  legacy := jsonb_set(legacy, '{recipes,1,isArchived}', 'false');
  response := public.save_home_workspace_v2(1, operation, legacy, owner_id);
  refreshed := response->'document';
  if refreshed#>'{collection,componentHistory}' is distinct from initial#>'{collection,componentHistory}'
    or refreshed#>'{collection,recipeFolders}' is distinct from initial#>'{collection,recipeFolders}'
    or refreshed#>'{collection,favoriteIDs}' is distinct from initial#>'{collection,favoriteIDs}'
    or refreshed#>'{collection,nextUp}' is distinct from initial#>'{collection,nextUp}'
    or refreshed#>'{collection,supportsRecipeActivity}' is distinct from 'true'::jsonb
    or refreshed#>'{collection,setups,espresso,targets}' is distinct from '{"dose":18}'::jsonb
    or refreshed#>>'{collection,setups,espresso,technique}' is distinct from 'Bloom'
    or refreshed#>>'{collection,setups,espresso,equipment,0,role}' is distinct from 'grinder'
    or refreshed#>'{collection,pin}' is not null then
    raise exception 'Legacy v2 write lost activity or undid a legacy change';
  end if;
  if jsonb_array_length(refreshed->'attempts') <> 2
    or refreshed#>'{attempts,0}' is distinct from legacy#>'{attempts,0}'
    or refreshed#>>'{attempts,1,caption}' is distinct from 'Updated'
    or refreshed#>>'{attempts,1,coverPhoto}' is distinct from 'cover.jpg'
    or refreshed#>'{attempts,1,componentBatches}' is distinct from initial#>'{attempts,0,componentBatches}'
    or refreshed#>'{recipes,1}' is distinct from initial#>'{recipes,1}' then
    raise exception 'Older writer corrupted cup history or exposed a hidden edition';
  end if;
  if public.save_home_workspace_v2(1, operation, legacy, owner_id) is distinct from response then
    raise exception 'Duplicate activity write changed receipt';
  end if;
  -- New clients can explicitly clear these fields and link an ingredient in
  -- a new version. A writer from before collections knows none of them.
  linked := '{"id":"720EA27E-E76B-4B5A-BB78-000000000003","number":2,
     "content":{"name":"Latte with oat milk",
       "ingredients":[{"id":"650DCF24-46E2-4739-8098-000000000001","name":"Oat milk"}],
       "steps":[{"id":"30027325-2BF9-498D-B44E-000000000002","instruction":"Pour oat milk",
                 "ingredientIDs":["650DCF24-46E2-4739-8098-000000000001"]}]}}';
  refreshed := refreshed #- '{collection,nextUp}' #- '{attempts,1,coverPhoto}';
  refreshed := jsonb_set(refreshed, '{collection,favoriteIDs}', '[]');
  refreshed := jsonb_set(refreshed, '{recipes,0,versions,1}', linked);
  refreshed := jsonb_set(refreshed, '{recipeDrafts}', jsonb_build_array(linked - 'number'));
  refreshed := jsonb_set(refreshed, '{retainedVersions}', jsonb_build_array(jsonb_build_object('version', linked)));
  refreshed := jsonb_set(refreshed, '{attempts,1,preparation}', linked->'content');
  refreshed := jsonb_set(refreshed, '{sessions}', jsonb_build_array(jsonb_build_object(
    'id', gen_random_uuid(), 'attempt', refreshed#>'{attempts,1}')));
  response := public.save_home_workspace_v2(2, gen_random_uuid(), refreshed, owner_id);
  if response->'document' is distinct from refreshed then raise exception 'Explicit activity clear lost'; end if;
  legacy := (refreshed - 'collection') #- '{recipes,0,versions,1,content,steps,0,ingredientIDs}'
           #- '{attempts,1,componentBatches}' #- '{attempts,1,caption}'
           #- '{attempts,1,preparation,steps,0,ingredientIDs}'
           #- '{sessions,0,attempt,componentBatches}' #- '{sessions,0,attempt,preparation,steps,0,ingredientIDs}'
           #- '{recipeDrafts,0,content,steps,0,ingredientIDs}' #- '{retainedVersions,0,version,content,steps,0,ingredientIDs}';
  response := public.save_home_workspace_v1(3, gen_random_uuid(), legacy, owner_id);
  if response->'document' is distinct from refreshed then
    raise exception 'Legacy v1 write lost the library, step links, or attempt data';
  end if;
  begin
    perform public.save_home_workspace_v1(4, gen_random_uuid(),
      jsonb_set(legacy, '{recipes,0,versions,1,content,steps,0,instruction}', '"Change"'), owner_id);
    raise exception 'Legacy content change bypassed immutable check';
  exception when sqlstate 'PT409' then null;
  end;
  begin
    perform public.save_home_workspace_v2(4, gen_random_uuid(),
      refreshed #- '{recipes,0,versions,1,content,steps,0,ingredientIDs}', owner_id);
    raise exception 'Activity-aware link removal bypassed immutable check';
  exception when sqlstate 'PT409' then null;
  end;
  begin
    perform public.save_home_workspace_v1(4, gen_random_uuid(),
      jsonb_set(legacy, '{recipes,0,versions,1,content,steps,0,ingredientIDs}', '[]'), owner_id);
    raise exception 'Legacy link change bypassed immutable check';
  exception when sqlstate 'PT409' then null;
  end;
  if public.get_home_workspace_v1(owner_id) is distinct from response then
    raise exception 'Rejected conflict affected the stored document';
  end if;
end;
$$;
set local request.jwt.claim.sub = 'dd5892eb-15b8-4fa5-aadb-1f7378d5ab25';
do $$
begin
  begin
    perform public.get_home_workspace_v1('d61d0471-44c8-4075-a211-3484b3ff1381');
    raise exception 'Other owner could read private activity';
  exception when insufficient_privilege then null;
  end;
end;
$$;
rollback;
