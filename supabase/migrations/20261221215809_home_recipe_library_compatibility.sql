-- A v1 app decodes the workspace and writes the whole document back without
-- collection metadata or per-cup captions. At the existing locked update, keep
-- those unknown fields. Never reinsert deleted attempts or alter recipe versions.
-- A library-aware writer always sends an explicit collection, even when empty.
create or replace function private.preserve_home_recipe_library_v1()
returns trigger language plpgsql security invoker set search_path = '' as $$
declare
  captions jsonb;
  attempts jsonb;
begin
  if new.document ? 'collection' or not (old.document ? 'collection') then
    return new;
  end if;
  new.document := jsonb_set(new.document, '{collection}', old.document->'collection');
  if jsonb_typeof(old.document->'attempts') = 'array'
     and jsonb_typeof(new.document->'attempts') = 'array' then
    select jsonb_object_agg(lower(item->>'id'), item->'caption') into captions
      from jsonb_array_elements(old.document->'attempts') item
      where item->>'id' is not null and jsonb_typeof(item->'caption') = 'string';
    if captions is not null then
      select jsonb_agg(
        case when not (item ? 'caption') and captions ? lower(item->>'id')
          then jsonb_set(item, '{caption}', captions->lower(item->>'id'))
          else item end order by position
      ) into attempts
        from jsonb_array_elements(new.document->'attempts') with ordinality as incoming(item, position);
      if attempts is not null then
        new.document := jsonb_set(new.document, '{attempts}', attempts);
      end if;
    end if;
  end if;
  if octet_length(new.document::text) > 8000000 then
    raise exception 'Invalid Home workspace';
  end if;
  return new;
end;
$$;
revoke all on function private.preserve_home_recipe_library_v1() from public, anon, authenticated;

drop trigger if exists preserve_home_recipe_library on public.home_recipe_workspaces;
create trigger preserve_home_recipe_library before update of document on public.home_recipe_workspaces
  for each row execute function private.preserve_home_recipe_library_v1();

-- A media upload happens before the document commit. Verify the owner and
-- migration without sending a document or image to a server missing v2.
create or replace function public.home_recipe_library_ready_v1(p_owner_id uuid)
returns boolean language sql stable security invoker set search_path = '' as $$
  select coalesce(auth.uid() = p_owner_id, false);
$$;
revoke all on function public.home_recipe_library_ready_v1(uuid) from public, anon;
grant execute on function public.home_recipe_library_ready_v1(uuid) to authenticated;

-- The separate name is an availability check. A client with library fields must
-- never retry on v1 if this migration is absent. All owner, revision, operation,
-- size, immutable-version and linked-recipe checks remain in the original writer.
create or replace function public.save_home_workspace_v2(
  p_expected_revision bigint, p_operation_id uuid, p_document jsonb, p_owner_id uuid
) returns jsonb language plpgsql security invoker set search_path = '' as $$
begin
  if jsonb_typeof(p_document->'collection') is distinct from 'object'
    or jsonb_typeof(p_document->'attempts') is distinct from 'array' then
    raise exception 'Invalid Home collection';
  end if;
  return public.save_home_workspace_v1(p_expected_revision, p_operation_id, p_document, p_owner_id);
end;
$$;
revoke all on function public.save_home_workspace_v2(bigint, uuid, jsonb, uuid) from public, anon;
grant execute on function public.save_home_workspace_v2(bigint, uuid, jsonb, uuid) to authenticated;
