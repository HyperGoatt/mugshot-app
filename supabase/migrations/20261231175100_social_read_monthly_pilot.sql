begin;

-- Existing grants keep their count and end date. Only an explicit operator
-- update can opt a named account into the monthly budget alone.
alter table private.social_read_budget
  add column monthly_only boolean not null default false,
  alter column allowance drop not null,
  alter column expires_at drop not null,
  add constraint social_read_grant_terms check (
    (monthly_only and allowance is null and expires_at is null)
    or (not monthly_only and allowance is not null and expires_at is not null)
  );

create or replace function private.social_read_available(p_actor uuid) returns boolean
language sql stable set search_path='' as $$
  select exists (
    select from private.social_read_policy p
    where p.mode='release' or (p.mode='pilot' and exists (
      select from private.social_read_budget b where b.actor=p_actor
        and (b.monthly_only or
             (b.expires_at>clock_timestamp() and cardinality(b.jobs)<b.allowance))
    ))
  )
$$;

-- Both the direct and queued readers use the same UTC ledger. Reserve a
-- whole cent before dispatch and let the existing settlement refund unused
-- capacity. Never reset the month, job history or device consent on upgrade.
create or replace function public.reserve_social_read_v1(p_actor uuid,p_job uuid)
returns boolean language plpgsql security definer set search_path='' as $$
declare
  v_mode text;
  v_cap integer;
  v_period date;
begin
  perform private.social_read_lock(p_actor);
  if private.is_live_account_as(p_actor) is not true then return false; end if;
  select mode into v_mode from private.social_read_policy where singleton for share;
  if not private.social_read_available(p_actor) then return false; end if;
  v_cap := case v_mode when 'release' then 25000000 else 10000000 end;
  v_period := date_trunc('month',clock_timestamp() at time zone 'UTC')::date;
  if p_job is null then
    return not exists (select from private.social_read_months where period=v_period and used_micros>v_cap-10000);
  end if;
  if exists(select from private.social_read_charges where actor=p_actor and job=p_job) then return false; end if;
  insert into private.social_read_months(period) values (v_period) on conflict do nothing;
  perform from private.social_read_months where period=v_period and used_micros<=v_cap-10000 for update;
  if not found then return false; end if;
  if v_mode='pilot' then
    -- Recheck the grant under lock. Keep old job IDs for replay protection.
    -- Only counted grants need to append IDs to the legacy array.
    perform from private.social_read_budget
      where actor=p_actor and monthly_only and not (p_job=any(jobs)) for share;
    if not found then
      update private.social_read_budget set jobs=array_append(jobs,p_job)
        where actor=p_actor and not monthly_only and expires_at>clock_timestamp()
          and cardinality(jobs)<allowance and not (p_job=any(jobs));
      if not found then return false; end if;
    end if;
  end if;
  insert into private.social_read_charges(actor,job,period) values(p_actor,p_job,v_period);
  update private.social_read_months set used_micros=used_micros+10000 where period=v_period;
  return true;
end $$;

revoke all on function private.social_read_available(uuid) from public,anon,authenticated,service_role;
revoke all on function public.reserve_social_read_v1(uuid,uuid) from public,anon,authenticated;
grant execute on function public.reserve_social_read_v1(uuid,uuid) to service_role;

commit;
