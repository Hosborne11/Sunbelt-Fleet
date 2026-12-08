-- =====================================================================
-- 020 · New machines sync on their own · machine-type icons
--
--   Linking
--   * A machine new to any telematics feed is linked the moment it arrives (it used to wait up to
--     30 minutes), and the 30-minute pass keeps catching anything missed.
--   * A machine added to Fleet again (same full serial) takes its link back from the retired record,
--     and the telematics unit is marked active again so it shows live.
--   * public.telematics_link_status   why each in-service machine is or isn't linked, with candidates
--   * public.new_telematics_units     machines your feeds send that aren't in Fleet yet
--   * public.link_asset_telematics()  link a machine to a unit by hand (moves the link if needed)
--   * public.dismiss_telematics_unit() hide a unit from the new-machines list (or bring it back)
--
--   History
--   * Machines that first report after this migration get their history (3 years) queued once
--     they're linked to a machine in Fleet; Deere machines once their Operations Center id is
--     mapped (6:10 AM daily).
--
--   Icons
--   * Categories get machine-type icons by name (Excavator, Dozer, Skid Steer, Loader, Roller ...).
--     Only categories still on one of the old generic icons are changed.
--
-- Run after 019. Safe to re-run.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) Linking by serial, now also taking a link back from a retired record
-- ---------------------------------------------------------------------
create or replace function public.serial_matches(p_registry text, p_pin text, p_serial text) returns boolean
language sql immutable as $$
  select public.norm_serial(p_registry) is not null
     and (public.norm_serial(p_registry) in (public.norm_serial(p_pin), public.norm_serial(p_serial))
          or (length(public.norm_serial(p_registry)) between 5 and 8
              and public.norm_serial(p_pin) like '%' || public.norm_serial(p_registry)))
$$;

create or replace function public.link_telematics() returns int
language plpgsql security definer set search_path = public, fleet as $$
declare n int := 0; m int; r record;
begin
  -- a) unlinked machines whose serial matches exactly one unit that no other machine holds
  with cand as (
    select a.id as asset_id, f.id as fleet_id
      from public.assets a
      join fleet.assets f on public.serial_matches(a.serial_number, f.pin, f.serial_number)
     where a.telematics_asset_id is null
       and not exists (select 1 from public.assets x where x.telematics_asset_id = f.id)
  ), one_per_asset as (
    select asset_id, (array_agg(fleet_id))[1] as fleet_id
      from cand group by asset_id having count(distinct fleet_id) = 1
  ), one_per_unit as (
    select fleet_id, (array_agg(asset_id))[1] as asset_id
      from one_per_asset group by fleet_id having count(*) = 1
  )
  update public.assets a set telematics_asset_id = u.fleet_id
    from one_per_unit u where a.id = u.asset_id;
  get diagnostics m = row_count;
  n := n + m;

  -- b) the same machine added again: an in-service record whose FULL serial matches a unit that a
  --    retired record still holds takes the link (only when it's the one and only such match)
  for r in
    with cand as (
      select a.id as asset_id, f.id as fleet_id, old.id as old_id
        from public.assets a
        join fleet.assets f
          on public.norm_serial(a.serial_number) in (public.norm_serial(f.pin), public.norm_serial(f.serial_number))
        join public.assets old on old.telematics_asset_id = f.id and old.status = 'retired'
       where a.telematics_asset_id is null
         and a.status <> 'retired'
         and public.norm_serial(a.serial_number) is not null
    ), per_asset as (
      select asset_id, (array_agg(fleet_id))[1] as fleet_id, (array_agg(old_id))[1] as old_id
        from cand group by asset_id having count(*) = 1
    )
    select p.* from per_asset p
     where (select count(*) from per_asset q where q.fleet_id = p.fleet_id) = 1
  loop
    update public.assets set telematics_asset_id = null where id = r.old_id;
    update public.assets set telematics_asset_id = r.fleet_id where id = r.asset_id;
    update fleet.assets set status = 'active' where id = r.fleet_id and status = 'sold';
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.link_telematics() from public, anon, authenticated;

-- Link the moment a feed sends a machine Fleet hasn't seen before. Never lets a linking problem
-- interrupt the telematics sync itself.
create or replace function public.fleet_units_added() returns trigger
language plpgsql security definer set search_path = public, fleet as $$
begin
  if exists (select 1 from new_units) then
    begin
      perform public.link_telematics();
    exception when others then
      raise warning 'link_telematics after new unit: %', sqlerrm;
    end;
  end if;
  return null;
end $$;
drop trigger if exists fleet_units_added on fleet.assets;
create trigger fleet_units_added after insert on fleet.assets
  referencing new table as new_units
  for each statement execute function public.fleet_units_added();

-- ---------------------------------------------------------------------
-- 2) Units hidden from the new-machines list
-- ---------------------------------------------------------------------
create table if not exists public.telematics_dismissed (
  telematics_asset_id uuid primary key references fleet.assets(id) on delete cascade,
  dismissed_at        timestamptz not null default now(),
  dismissed_by        uuid
);
alter table public.telematics_dismissed enable row level security;
drop policy if exists staff_all on public.telematics_dismissed;
create policy staff_all on public.telematics_dismissed for all to authenticated using (true) with check (true);
grant select, insert, update, delete on public.telematics_dismissed to authenticated;

-- ---------------------------------------------------------------------
-- 3) Why each in-service machine is or isn't linked
--    linked | linked_inactive | no_serial | not_found | pending | duplicate_serial | ambiguous | taken
-- ---------------------------------------------------------------------
drop view if exists public.telematics_link_status;
create view public.telematics_link_status with (security_invoker = true) as
select a.id as asset_id, a.asset_number, a.serial_number, a.telematics_asset_id,
       case
         when a.telematics_asset_id is not null and lf.status = 'sold'  then 'linked_inactive'
         when a.telematics_asset_id is not null                         then 'linked'
         when public.norm_serial(a.serial_number) is null               then 'no_serial'
         when c.n_match = 0                                             then 'not_found'
         when c.n_match = 1 and c.n_free = 1 and rv.n = 0               then 'pending'
         when c.n_match = 1 and c.n_free = 1                            then 'duplicate_serial'
         when c.n_match > 1                                             then 'ambiguous'
         else 'taken'
       end as link_status,
       lf.source_code   as linked_source,
       ls.display_name  as linked_source_name,
       lf.last_seen_at  as linked_last_seen_at,
       rv.asset_numbers as same_serial_assets,
       coalesce(c.candidates, '[]'::jsonb) as candidates
  from public.assets a
  left join fleet.assets  lf on lf.id = a.telematics_asset_id
  left join fleet.sources ls on ls.code = lf.source_code
  -- telematics units this machine's serial matches (only looked up when it isn't linked)
  left join lateral (
    select count(*)                               as n_match,
           count(*) filter (where h.id is null)   as n_free,
           jsonb_agg(jsonb_build_object(
             'id', f.id, 'source_code', f.source_code, 'source_name', s.display_name,
             'name', coalesce(f.oem_equipment_name, f.display_name, f.unit_number),
             'make', f.oem_name, 'model', f.model, 'pin', coalesce(f.pin, f.serial_number),
             'last_seen_at', f.last_seen_at,
             'held_by_id', h.id, 'held_by', h.asset_number, 'held_by_status', h.status)
             order by f.last_seen_at desc nulls last) as candidates
      from fleet.assets f
      join fleet.sources s on s.code = f.source_code
      left join public.assets h on h.telematics_asset_id = f.id
     where a.telematics_asset_id is null
       and public.serial_matches(a.serial_number, f.pin, f.serial_number)
  ) c on true
  -- other unlinked in-service machines in Fleet with the same serial
  left join lateral (
    select count(*) as n, string_agg(o.asset_number, ', ' order by o.asset_number) as asset_numbers
      from public.assets o
     where a.telematics_asset_id is null
       and o.id <> a.id and o.status <> 'retired' and o.telematics_asset_id is null
       and public.norm_serial(o.serial_number) = public.norm_serial(a.serial_number)
  ) rv on true
 where a.status <> 'retired';
grant select on public.telematics_link_status to authenticated;

-- ---------------------------------------------------------------------
-- 4) Machines your feeds send that aren't in Fleet yet
--    (skips OneStep trucks, which Fleet adds on its own; units not heard from in 30 days; units marked
--    sold; dismissed units; and a machine already in Fleet through another feed, like a JD Hitachi
--    that reports to both Deere and Hitachi)
-- ---------------------------------------------------------------------
drop view if exists public.new_telematics_units;
create view public.new_telematics_units with (security_invoker = true) as
select f.id as telematics_asset_id, f.source_code, s.display_name as source_name,
       coalesce(f.oem_equipment_name, f.display_name, f.unit_number,
                concat_ws(' ', f.oem_name, f.model)) as name,
       f.oem_name as make, f.model, coalesce(f.pin, f.serial_number) as serial_number,
       f.first_seen_at, f.last_seen_at,
       -- "220 - JD 85P" -> 220; "011 - 331G/456680" -> 011
       substring(coalesce(f.oem_equipment_name, f.display_name, '') from '^\s*([0-9]{2,4})\s*[-–]') as suggested_number,
       j.type as deere_type,
       m.id as match_asset_id, m.asset_number as match_asset_number
  from fleet.assets f
  join fleet.sources s on s.code = f.source_code
  left join public.jd_report_machines j
    on public.norm_serial(j.serial_number) in (public.norm_serial(f.pin), public.norm_serial(f.serial_number))
  left join lateral (
    select a.id, a.asset_number
      from public.assets a
     where a.telematics_asset_id is null and a.status <> 'retired'
       and public.serial_matches(a.serial_number, f.pin, f.serial_number)
     order by a.asset_number
     limit 1
  ) m on true
 where f.source_code <> 'onestep'
   and f.status <> 'sold'
   and f.last_seen_at > now() - interval '30 days'
   and not exists (select 1 from public.assets a where a.telematics_asset_id = f.id)
   and not exists (select 1 from public.telematics_dismissed d where d.telematics_asset_id = f.id)
   and not exists (
     select 1 from public.assets a
       join fleet.assets g on g.id = a.telematics_asset_id
      where g.id <> f.id
        and public.norm_serial(coalesce(g.pin, g.serial_number)) = public.norm_serial(coalesce(f.pin, f.serial_number)));
grant select on public.new_telematics_units to authenticated;

-- the ones you've hidden, so they can be brought back
drop view if exists public.dismissed_telematics_units;
create view public.dismissed_telematics_units with (security_invoker = true) as
select f.id as telematics_asset_id, f.source_code, s.display_name as source_name,
       coalesce(f.oem_equipment_name, f.display_name, f.unit_number, concat_ws(' ', f.oem_name, f.model)) as name,
       f.model, coalesce(f.pin, f.serial_number) as serial_number, d.dismissed_at
  from public.telematics_dismissed d
  join fleet.assets f on f.id = d.telematics_asset_id
  join fleet.sources s on s.code = f.source_code;
grant select on public.dismissed_telematics_units to authenticated;

-- ---------------------------------------------------------------------
-- 5) Link by hand / hide a unit
-- ---------------------------------------------------------------------
create or replace function public.link_asset_telematics(p_asset uuid, p_unit uuid) returns jsonb
language plpgsql security definer set search_path = public, fleet as $$
declare v_asset public.assets%rowtype; v_from text;
begin
  select * into v_asset from public.assets where id = p_asset;
  if not found then raise exception 'Machine not found'; end if;
  if not exists (select 1 from fleet.assets where id = p_unit) then raise exception 'Telematics unit not found'; end if;

  -- whoever holds the unit now gives it up
  select asset_number into v_from from public.assets where telematics_asset_id = p_unit and id <> p_asset;
  update public.assets set telematics_asset_id = null where telematics_asset_id = p_unit and id <> p_asset;
  update public.assets set telematics_asset_id = p_unit where id = p_asset;
  if v_asset.status <> 'retired' then
    update fleet.assets set status = 'active' where id = p_unit and status = 'sold';
  end if;
  delete from public.telematics_dismissed where telematics_asset_id = p_unit;

  -- hour meter, jobsite and history right away instead of on the next pass
  perform public.sync_telematics_to_registry(7);
  perform fleet.queue_new_unit_history(p_unit);
  return jsonb_build_object('linked', true, 'moved_from', v_from);
end $$;
revoke all on function public.link_asset_telematics(uuid, uuid) from public, anon;
grant execute on function public.link_asset_telematics(uuid, uuid) to authenticated;

create or replace function public.dismiss_telematics_unit(p_unit uuid, p_dismiss boolean default true) returns void
language plpgsql security definer set search_path = public, fleet as $$
begin
  if p_dismiss then
    insert into public.telematics_dismissed (telematics_asset_id, dismissed_by)
    values (p_unit, auth.uid()) on conflict (telematics_asset_id) do nothing;
  else
    delete from public.telematics_dismissed where telematics_asset_id = p_unit;
  end if;
end $$;
revoke all on function public.dismiss_telematics_unit(uuid, boolean) from public, anon;
grant execute on function public.dismiss_telematics_unit(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- 6) History for new machines, queued automatically
-- ---------------------------------------------------------------------
alter table fleet.settings add column if not exists auto_history_since timestamptz;
-- machines first seen in the last two weeks count as new (catches the one you just added)
update fleet.settings set auto_history_since = now() - interval '14 days' where auto_history_since is null;

-- p_unit given: that unit regardless of when it was first seen (used when you link one by hand)
create or replace function fleet.queue_new_unit_history(p_unit uuid default null) returns int
language plpgsql security definer set search_path = fleet, public as $$
declare n int := 0; v_years int; v_since timestamptz; r record;
begin
  select coalesce(history_years, 3), coalesce(auto_history_since, now()) into v_years, v_since
    from fleet.settings limit 1;
  for r in
    select a.id, a.source_code
      from fleet.assets a
      join fleet.sources s on s.code = a.source_code
     where s.enabled
       and (p_unit is null or a.id = p_unit)
       and (p_unit is not null or a.first_seen_at >= v_since)
       and ((a.source_code = 'deere' and s.platform_base_url is not null and a.oem_principal_id is not null)
            or (a.source_code <> 'deere' and s.hours_path_template is not null))
       and exists (select 1 from public.assets x where x.telematics_asset_id = a.id)   -- in Fleet
       and not exists (select 1 from fleet.backfill_jobs j where j.asset_id = a.id)
  loop
    insert into fleet.backfill_jobs (source_code, asset_id, window_start, window_end)
    select r.source_code, r.id, gs, least(gs + interval '30 days', now())
      from generate_series(date_trunc('day', now() - make_interval(years => v_years)), now(), interval '30 days') gs
    on conflict (asset_id, window_start) do nothing;
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function fleet.queue_new_unit_history(uuid) from public, anon, authenticated;

-- every hour at :25 (Deere's id mapping runs at 6:10 AM, so a new Deere machine queues that morning)
select cron.unschedule(jobname) from cron.job where jobname = 'fleet-new-unit-history';
select cron.schedule('fleet-new-unit-history', '25 * * * *', $$ select fleet.queue_new_unit_history() $$);

-- ---------------------------------------------------------------------
-- 7) Machine-type icons for categories (only those still on an old generic icon)
-- ---------------------------------------------------------------------
update public.equipment_categories set icon = case
    when name ~* 'skid|track loader|\mctl\M|compact track'        then 'skid-steer'
    when name ~* 'backhoe'                                         then 'backhoe'
    when name ~* 'excavat|trackhoe|track hoe'                      then 'excavator'
    when name ~* 'dozer|crawler'                                   then 'dozer'
    when name ~* 'articulat|\madt\M|haul truck|off.?road truck'    then 'adt'
    when name ~* 'loader'                                          then 'wheel-loader'
    when name ~* 'roller|compactor|compaction|tamper'              then 'roller'
    when name ~* 'grader'                                          then 'grader'
    when name ~* 'trailer|lowboy'                                  then 'trailer'
    when name ~* 'dump'                                            then 'dump-truck'
    when name ~* 'pickup|pick-up|vehicle|work truck|service truck|\mvan\M|\mcar\M|\mtrucks?\M' then 'pickup'
    else icon end
 where icon is null or icon in ('truck', 'container', 'wrench', 'circle-dot', 'construction', 'box');

-- link anything that already matches, now
select public.link_telematics();

notify pgrst, 'reload schema';
