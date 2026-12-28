begin;

-- No grants are provisioned by this migration. Each opt-in pilot has an
-- expiry and a small hard cap. Never keep links, content, tokens or results.
create table private.social_read_budget (
  actor uuid primary key references auth.users(id) on delete cascade,
  allowance smallint not null check (allowance between 1 and 25),
  expires_at timestamptz not null check (isfinite(expires_at)),
  jobs uuid[] not null default '{}'::uuid[],
  check (cardinality(jobs) <= allowance and array_position(jobs,null::uuid) is null)
);
alter table private.social_read_budget enable row level security;
revoke all on private.social_read_budget from public, anon, authenticated, service_role;

-- Only the authenticated worker may ask. A null job is a free preflight.
-- PostgreSQL rechecks the predicate under the row lock, including on a
-- simultaneous replay. Timeouts never refund an ambiguous provider charge.
create function public.reserve_social_read_v1(p_actor uuid, p_job uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_live_account_as(p_actor) then return false; end if;
  if p_job is null then
    return exists (
      select 1 from private.social_read_budget
      where actor = p_actor and expires_at > clock_timestamp() and cardinality(jobs) < allowance
    );
  end if;
  update private.social_read_budget
  set jobs = array_append(jobs, p_job)
  where actor = p_actor and expires_at > clock_timestamp()
    and cardinality(jobs) < allowance and not (p_job = any(jobs));
  return found;
end;
$$;
revoke all on function public.reserve_social_read_v1(uuid, uuid) from public, anon, authenticated;
grant execute on function public.reserve_social_read_v1(uuid, uuid) to service_role;

commit;
