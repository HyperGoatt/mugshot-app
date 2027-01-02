-- Older clients decode and re-encode the entire workspace. Even a client
-- that sends collection may predate recipe activity. Recover only unknown
-- fields on surviving identities, within the original writer's owner lock.
create or replace function private.preserve_home_activity_v1(
  prior jsonb, incoming jsonb, section text
) returns jsonb language plpgsql immutable security invoker set search_path = '' as $$
declare
  fields text[] := '{}';
  children text[] := '{}';
  field_name text;
  result jsonb := incoming;
  indexed jsonb;
begin
  if prior is null or incoming is null or prior = incoming then return incoming; end if;

  if section in ('recipes','versions','steps','attempts','attemptDrafts','attemptConflicts',
                 'sessions','preparationConflicts','recipeDrafts','retainedVersions') then
    if jsonb_typeof(prior) <> 'array' or jsonb_typeof(incoming) <> 'array' then return incoming; end if;
    -- Match UUIDs regardless of case. Iterate only the incoming rows, in
    -- their order. In particular never restore a deleted attempt or draft.
    select jsonb_object_agg(lower(coalesce(item->>'id',item#>>'{version,id}')), item)
      into indexed from jsonb_array_elements(prior) item
      where coalesce(item->>'id',item#>>'{version,id}') is not null;
    if indexed is null then return incoming; end if;
    select jsonb_agg(private.preserve_home_activity_v1(
        indexed->lower(coalesce(item->>'id',item#>>'{version,id}')), item, section || '[]'
      ) order by position) into result
      from jsonb_array_elements(incoming) with ordinality as rows(item, position);
    return coalesce(result, incoming);
  end if;

  if jsonb_typeof(prior) <> 'object' or jsonb_typeof(incoming) <> 'object' then return incoming; end if;
  case
    when section = 'workspace' then
      if prior#>'{collection,supportsRecipeActivity}' is distinct from 'true'::jsonb
        or incoming#>'{collection,supportsRecipeActivity}' = 'true'::jsonb then return incoming; end if;
      -- When collection itself is absent the original v1 trigger restores it
      -- and missing captions. Do not preempt that trigger by creating it here.
      children := array['collection','recipes','attempts','attemptDrafts','attemptConflicts',
                        'sessions','preparationConflicts','recipeDrafts','retainedVersions'];
    when section = 'collection' then
      fields := array['supportsRecipeActivity','nextUp','favoriteIDs','recipeFolders','componentHistory'];
      children := array['setups'];
    when section = 'setups' then
      for field_name in select jsonb_object_keys(incoming) loop
        if prior ? field_name then
          result := jsonb_set(result, array[field_name], private.preserve_home_activity_v1(
            prior->field_name, incoming->field_name, 'setup'));
        end if;
      end loop;
    when section = 'setup' then fields := array['targets','technique'];
    when section = 'recipes[]' then
      if prior->'isPostEdition' = 'true'::jsonb then
        fields := array['isPostEdition','editionForDraft','editionAudience'];
        result := jsonb_set(result,'{isArchived}','true');
      end if;
      children := array['versions'];
    when section = 'retainedVersions[]' then children := array['version'];
    when section in ('versions[]','version','recipeDrafts[]') then children := array['content'];
    when section in ('sessions[]','preparationConflicts[]') then
      if lower(prior#>>'{attempt,id}') = lower(incoming#>>'{attempt,id}') then children := array['attempt']; end if;
    when section in ('attempt','attempts[]','attemptDrafts[]','attemptConflicts[]') then
      fields := array['componentBatches'];
      if (incoming->'photoNames') ? (prior->>'coverPhoto') then fields := array_append(fields,'coverPhoto'); end if;
      children := array['preparation','targets'];
    when section in ('content','preparation','targets') then children := array['steps'];
    when section = 'steps[]' then fields := array['ingredientIDs'];
    else return incoming;
  end case;
  foreach field_name in array fields loop
    if prior ? field_name and not (incoming ? field_name) then
      result := jsonb_set(result, array[field_name], prior->field_name);
    end if;
  end loop;
  foreach field_name in array children loop
    if prior ? field_name and incoming ? field_name then
      result := jsonb_set(result, array[field_name], private.preserve_home_activity_v1(
        prior->field_name, incoming->field_name, field_name));
    end if;
  end loop;
  return result;
end;
$$;
revoke all on function private.preserve_home_activity_v1(jsonb,jsonb,text) from public, anon, authenticated;

-- Step-to-ingredient links are part of immutable content, so restoring them
-- in a table trigger would be too late. Both v1 and v2 use this same writer.
-- Preserve its checks, privileges, PT409 mapping, and duplicate receipts.
do $$
declare
  definition text := pg_get_functiondef('public.save_home_workspace_v1(bigint,uuid,jsonb,uuid)'::regprocedure);
  insertion integer := strpos(definition, 'for recipe in select value from jsonb_array_elements(p_document->''recipes'') loop');
begin
  if strpos(definition, 'private.preserve_home_activity_v1(') <> 0 then return; end if;
  if insertion = 0 or strpos(definition, 'HOME_WORKSPACE_CONFLICT') = 0
    or strpos(definition, 'HOME_WORKSPACE_CONFLICT') >= insertion
    or strpos(definition, 'Immutable recipe version conflict') <= insertion
    or strpos(definition, 'PT409') = 0 then
    raise exception 'Expected Home writer contract is missing';
  end if;
  execute overlay(definition placing $patch$p_document := private.preserve_home_activity_v1(state.document, p_document, 'workspace');
  if octet_length(p_document::text) > 8000000 then raise exception 'Invalid Home workspace'; end if;

  $patch$ from insertion for 0);
end;
$$;
