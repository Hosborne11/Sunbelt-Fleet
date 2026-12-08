-- =====================================================================
-- 019 · John Deere "NewUtilization" report, rebuilt from Fleet
--   Replaces the manual Operations Center download (NewUtilization_YYYY-MM-DD.csv).
--
--   public.pbi_jd_utilization       one row per Operations Center machine per day, the export's
--                                   28 columns (snake_case) plus report_date. pbi-export serves it
--                                   to Power BI with Deere's exact headers, "---" for blanks.
--   public.report_jd_utilization()  the report for one day, exact headers, run it in the SQL editor:
--                                     select * from public.report_jd_utilization('2026-12-06');
--   public.jd_report_machines       Make / Type / Model as Operations Center shows them (seeded from
--                                   the 12/7/2026 export). Machines added later use Fleet's values.
--   Two columns after Deere's 28:
--     Project ID  the jobsite's job number where the machine was that day; on days it sat still,
--                 the jobsite where it was last seen (blank when that spot isn't on a jobsite)
--     Key         serial|M/D/YYYY, e.g. 1FFDBP70HGF240057|11/16/2026
--
--   From Fleet now: Total Fuel (gal), Idle (h), Total Hours, Last Known Latitude / Longitude.
--   Deere's Total Hours = Idle + Low + Medium + High (engine hours; Key On isn't counted), which is
--   what Fleet's engine-hour meter measures. Working, Transport and Key On fuel are always "---" in
--   Deere's own export. Key On (h), Low / Medium / High Load (hours and fuel) and Idle (gal) only
--   come from Deere's Machine Measurements API, so they stay "---" until Deere approves it.
--   Like the export, a machine that didn't run that day shows "---" rather than 0.
--   Days are midnight-to-midnight Eastern; Fleet closes each day out at 6:00 AM the next morning,
--   so the newest day appears after that.
-- Run after 018. Safe to re-run.
-- =====================================================================

-- Operations Center organization number (the export's first column)
alter table public.report_settings add column if not exists jd_org_id text not null default '190186';

-- ---------------------------------------------------------------------
-- Make / Type / Model exactly as Operations Center lists them
-- ---------------------------------------------------------------------
create table if not exists public.jd_report_machines (
  serial_number text primary key,           -- "Machine Serial Number" as Operations Center shows it
  make          text,
  type          text,
  model         text,
  updated_at    timestamptz not null default now()
);
alter table public.jd_report_machines enable row level security;
drop policy if exists staff_all on public.jd_report_machines;
create policy staff_all on public.jd_report_machines for all to authenticated using (true) with check (true);
grant select, insert, update, delete on public.jd_report_machines to authenticated;

-- re-running never overwrites a row you've edited
insert into public.jd_report_machines (serial_number, make, type, model) values
  ('1P0317GJTSJ442234', 'JOHN DEERE', 'Skid Steer', '317G'),  -- 001 - 1P0317GJTSJ442234
  ('1T0331PACSFB11113', 'JOHN DEERE', 'Skid Steer', '331 P'),  -- 004 - 1T0331PACSFB11113
  ('1T0331PAPSFB10989', 'JOHN DEERE', 'Skid Steer', '331 P'),  -- 005 - 1T0331PAPSFB10989
  ('1T0331PALTFB33280', 'JOHN DEERE', 'Skid Steer', '331 P'),  -- 006 - 1T0331PALTFB33280
  ('1T0331GKLPF435101', 'JOHN DEERE', 'Skid Steer', '331G'),  -- 006 - 331G/435101
  ('NPM400911', 'CASE IH', 'Dozer', '550'),  -- 007 - 550/400911
  ('1T0331PAVSFB11050', 'JOHN DEERE', 'Skid Steer', '331 P'),  -- 009 - 1T0331PAVSFB11050
  ('1T0325GKLSJ476053', 'JOHN DEERE', 'Skid Steer', '325G'),  -- 010 - 1T0325GKLSJ476053
  ('1T0335PACRFF03459', 'JOHN DEERE', 'Skid Steer', '335 P'),  -- 010 - 335GP/03459
  ('1T0331GMHPF456680', 'JOHN DEERE', 'Skid Steer', '331G'),  -- 011 - 331G/456680
  ('T0750JX126626', 'JOHN DEERE', 'Dozer', '750J'),  -- 102 - 750J/126626
  ('1T0650JXVBD213018', 'JOHN DEERE', 'Dozer', '650J'),  -- 103 - 650J/213018
  ('NEDC16063', 'CASE IH', 'Dozer', '1650-M'),  -- 104 - 1650-M/C16063
  ('1T0700KXEKF350987', 'JOHN DEERE', 'Dozer', '700K'),  -- 105 - 700K/350987
  ('1T0650PALRLX09474', 'JOHN DEERE', 'Dozer', '650 P'),  -- 106 - 650P/09474
  ('1T0650KKLNF432091', 'JOHN DEERE', 'Dozer', '650K'),  -- 107 - 650K/432091
  ('1T0850LXPRF460652', 'JOHN DEERE', 'Dozer', '850L'),  -- 108 - 850L/460652
  ('1T0450PAKSMX13380', 'JOHN DEERE', 'Dozer', '450 P'),  -- 109 - 450P/13380
  ('1T0700PAKSFX13220', 'JOHN DEERE', 'Dozer', '700 P'),  -- 110 - 700P/13220
  ('1FF350PAPSF002162', 'JOHN DEERE', 'Excavator', '350 P'),  -- 1FF350PAPSF002162
  ('1T0325PAATJK18428', 'JOHN DEERE', 'Skid Steer', '325 P'),  -- 1T0325PAATJK18428
  ('FF01V4Q030960', 'JD HITACHI', 'Excavator', 'ZAXIS 270-3'),  -- 201 - ZX270LC-3/030960
  ('HCM1P700L0083160', 'JD HITACHI', 'Excavator', 'ZAXIS 85 USB-3'),  -- 202 - ZX85USB-3/083160
  ('1FFDBP70HGF240057', 'JD HITACHI', 'Excavator', 'ZAXIS 160-6'),  -- 203 - ZX160LC-6/240057
  ('DAC160K7NNGS7F1362', 'CASE IH', 'Excavator', 'CX-160-D'),  -- 204 - 160D/7F1362
  ('1FFDC270PJF440210', 'JD HITACHI', 'Excavator', 'ZAXIS 250-6'),  -- 205 - ZX250LC-6/440210
  ('1FFDDR70TMF940991', 'JD HITACHI', 'Excavator', 'ZAXIS 350-6'),  -- 206 - ZX350LC-6/940991
  ('1FF160PATRF000599', 'JOHN DEERE', 'Excavator', '160 P'),  -- 207 - 160P/000599
  ('HCMJAG60C00061163', 'JD HITACHI', 'Excavator', 'ZAXIS 470-6'),  -- 209 - ZX470LC-6/061163
  ('1FF250PAJPF000224', 'JOHN DEERE', 'Excavator', '250 P'),  -- 210 - 250P/000224
  ('DAC350K6NFS6P1415', 'CASE IH', 'Excavator', 'CX350C'),  -- 212 - CX350C/6P1415
  ('1FF050GXCEH281920', 'JOHN DEERE', 'Excavator', '50G'),  -- 213 - 50G/281920
  ('1FF250PACPF000279', 'JOHN DEERE', 'Excavator', '250 P'),  -- 214 - 250P/000279
  ('HCMDDQ60H00082662', 'HITACHI', 'Excavator', 'ZAXIS 350'),  -- 215 - Hitachi 350 #82662
  ('1FF135PATRF001953', 'JOHN DEERE', 'Excavator', '135 P'),  -- 217 - 1FF135PATRF001953
  ('1FF350PACRF001754', 'JOHN DEERE', 'Excavator', '350 P'),  -- 218 - 1FF350PACRF001754
  ('1FF350PACSF002568', 'JOHN DEERE', 'Excavator', '350 P'),  -- 220 - 1FF350PACSF002568
  ('1FF085PACSJ003000', 'JOHN DEERE', 'Excavator', '85 P'),  -- 220 - JD 85P
  ('BE250DT201548', 'JOHN DEERE', 'Articulated Dump Truck', '250D'),  -- 301 - 250D - 201548
  ('1DW310EXVMF712264', 'JOHN DEERE', 'Articulated Dump Truck', '310E'),  -- 303 - 310E/712264
  ('H1580113', 'HAMM', 'Roller', '3205 P'),  -- 401 - 3205P/580113
  ('H48072', 'HAMM', 'Roller', '3205 P'),  -- 402 H48072 Sunbelt Utilites
  ('H2110704', 'HAMM', 'Roller', 'H 11i'),  -- 406 - H11i/110704
  ('H2222652', 'HAMM', 'Roller', 'H 7i'),  -- 407 - H7i/222652
  ('H2222832', 'HAMM', 'Roller', 'H 7i'),  -- 408 - H7i/222832
  ('H2700275', 'HAMM', 'Roller', 'H 5i'),  -- 409 - H5i/700275
  ('H2700491', 'HAMM', 'Roller', 'H 7i'),  -- 410 - H7i/700491
  ('411 - H2306680', 'HAMM', 'Roller', 'HD 12 - VV'),  -- 411 - HD12VV/306680
  ('H2880908', 'HAMM', 'Roller', 'HC 50I'),  -- 412 - H2880908
  ('622059', 'VOLVO', 'Loader', 'L-60-H'),  -- 501 - Volvo L60H / 622059
  ('1YN544GALPLA00378', 'JOHN DEERE', 'Loader', '544 G'),  -- 502 - 544G/A00378
  ('1LU324PAAZB090767', 'JOHN DEERE', 'Loader', '324 P')   -- 504 - 324P/90767
on conflict (serial_number) do nothing;

-- ---------------------------------------------------------------------
-- The report, one row per machine per day
-- ---------------------------------------------------------------------
drop function if exists public.report_jd_utilization(date);
drop view if exists public.pbi_jd_utilization;
create view public.pbi_jd_utilization as
with machines as materialized (            -- every machine in the Operations Center org = Fleet's Deere feed
  select f.id, f.last_seen_at,
         coalesce(f.oem_equipment_name, f.pin, f.serial_number)  as nickname,
         coalesce(m.serial_number, f.serial_number, f.pin)       as machine_serial_number,
         coalesce(m.make, upper(f.oem_name), upper(app.make))    as make,
         coalesce(m.type, app.category)                          as type,
         coalesce(m.model, f.model, app.model)                   as model
    from fleet.assets f
    left join lateral (
      select j.serial_number, j.make, j.type, j.model
        from public.jd_report_machines j
       where public.norm_serial(j.serial_number) in (public.norm_serial(f.serial_number), public.norm_serial(f.pin))
       limit 1) m on true
    left join lateral (
      select a.make, a.model, c.name as category
        from public.assets a
        left join public.equipment_categories c on c.id = a.category_id
       where a.telematics_asset_id = f.id
          or public.norm_serial(a.serial_number) in (public.norm_serial(f.pin), public.norm_serial(f.serial_number))
       order by (a.telematics_asset_id = f.id) desc nulls last, (a.status <> 'retired') desc
       limit 1) app on true
   where f.source_code = 'deere'
),
span as (                                  -- first Deere day on file through the last closed-out day
  select min(r.reading_date) as first_day, max(r.reading_date) as last_day
    from fleet.daily_readings r
    join fleet.assets f on f.id = r.asset_id and f.source_code = 'deere'
),
days as (
  select g.d::date as report_date
    from span, generate_series(span.first_day, span.last_day, interval '1 day') g(d)
),
usage as (                                 -- the day's change in each meter; blank if a reading is missing
  select x.asset_id, x.reading_date, x.hours_used, x.idle_hours_used,
         fleet.to_gallons(x.fuel_used, x.fuel_units) as fuel_used_gal,
         coalesce(x.hours_used, 0) > 0 as ran
    from (
      select r.asset_id, r.reading_date, r.fuel_units,
             case when r.operating_hours - lag(r.operating_hours) over w is not null
                  then greatest(r.operating_hours - lag(r.operating_hours) over w, 0) end as hours_used,
             case when r.idle_hours - lag(r.idle_hours) over w is not null
                  then greatest(r.idle_hours - lag(r.idle_hours) over w, 0) end           as idle_hours_used,
             case when r.fuel_used_total - lag(r.fuel_used_total) over w is not null
                  then greatest(r.fuel_used_total - lag(r.fuel_used_total) over w, 0) end as fuel_used
        from fleet.daily_readings r
        join fleet.assets f on f.id = r.asset_id and f.source_code = 'deere'
      window w as (partition by r.asset_id order by r.reading_date)
    ) x
)
select dy.report_date,
       coalesce((select s.jd_org_id from public.report_settings s where s.id), '190186') as organization,
       mc.nickname, mc.machine_serial_number, mc.make, mc.type, mc.model,
       -- Deere writes these as text with two decimals ("2.00"); blank = "---"
       null::text as key_on_gal,  null::text as low_load_gal, null::text as medium_load_gal,
       null::text as high_load_gal, null::text as idle_gal,   null::text as working_gal,
       null::text as transport_gal,
       case when u.ran then round(u.fuel_used_gal, 2)::text end   as total_fuel_gal,
       null::text as key_on_h,    null::text as low_load_h,   null::text as medium_load_h,
       null::text as high_load_h,
       case when u.ran then round(u.idle_hours_used, 2)::text end as idle_h,
       null::text as working_h,   null::text as transport_h,
       case when u.ran then round(u.hours_used, 2)::text end      as total_hours,
       trim_scale(round(coalesce(lp.lat, dl.lat, st.lat)::numeric, 6))  as last_known_latitude,
       trim_scale(round(coalesce(lp.lng, dl.lng, st.lng)::numeric, 6))  as last_known_longitude,
       to_char(dy.report_date, 'Mon FMDD, YYYY')                         as report_start_date,
       '12:00 AM'::text                                                  as report_start_time,
       to_char(dy.report_date + 1, 'Mon FMDD, YYYY')                     as report_end_date,
       '12:00 AM'::text                                                  as report_end_time,
       pr.job_number                                                     as project_id,
       mc.machine_serial_number || '|' || to_char(dy.report_date, 'FMMM/FMDD/YYYY') as key
  from days dy
  join machines mc
    on mc.last_seen_at is null
    or (mc.last_seen_at at time zone 'America/New_York')::date >= dy.report_date   -- still in the org that day
  left join usage u on u.asset_id = mc.id and u.reading_date = dy.report_date
  -- last known position at midnight: newest ping before then, else the newest day position, else current
  left join lateral (
    select p.lat, p.lng
      from fleet.location_pings p
     where p.asset_id = mc.id
       and p.recorded_at < ((dy.report_date + 1)::timestamp at time zone 'America/New_York')
     order by p.recorded_at desc
     limit 1) lp on true
  left join lateral (
    select r.day_lat as lat, r.day_lng as lng
      from fleet.daily_readings r
     where lp.lat is null
       and r.asset_id = mc.id and r.reading_date <= dy.report_date and r.day_lat is not null
     order by r.reading_date desc
     limit 1) dl on true
  left join lateral (
    select s.lat, s.lng
      from fleet.asset_status s
     where lp.lat is null and dl.lat is null
       and s.asset_id = mc.id
       and s.location_at < ((dy.report_date + 1)::timestamp at time zone 'America/New_York')) st on true
  -- jobsite: that day's, or the one from the last day the machine reported a position
  left join lateral (
    select r.project_id
      from fleet.daily_readings r
     where r.asset_id = mc.id and r.reading_date <= dy.report_date
       and (r.day_lat is not null or r.project_id is not null)
     order by r.reading_date desc
     limit 1) pj on true
  left join fleet.projects pr on pr.id = pj.project_id;

revoke all on public.pbi_jd_utilization from anon, authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'powerbi_reader') then
    execute 'grant select on public.pbi_jd_utilization to powerbi_reader';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- One day, laid out exactly like the export (defaults to the newest closed-out day)
-- ---------------------------------------------------------------------
create or replace function public.report_jd_utilization(p_day date default null)
returns table ("Organization" text, "Nickname" text, "Machine Serial Number" text, "Make" text,
               "Type" text, "Model" text,
               "Key On (gal)" text, "Low Load (gal)" text, "Medium Load (gal)" text, "High Load (gal)" text,
               "Idle (gal)" text, "Working (gal)" text, "Transport (gal)" text, "Total Fuel (gal)" text,
               "Key On (h)" text, "Low Load (h)" text, "Medium Load (h)" text, "High Load (h)" text,
               "Idle (h)" text, "Working (h)" text, "Transport (h)" text, "Total Hours" text,
               "Last Known Latitude" numeric, "Last Known Longitude" numeric,
               "Report Start Date" text, "Report Start Time" text, "Report End Date" text,
               "Report End Time" text, "Project ID" text, "Key" text)
language sql stable security invoker set search_path = public as $$
  select v.organization, v.nickname, v.machine_serial_number, v.make, v.type, v.model,
         coalesce(v.key_on_gal::text, '---'),    coalesce(v.low_load_gal::text, '---'),
         coalesce(v.medium_load_gal::text, '---'), coalesce(v.high_load_gal::text, '---'),
         coalesce(v.idle_gal::text, '---'),      coalesce(v.working_gal::text, '---'),
         coalesce(v.transport_gal::text, '---'), coalesce(v.total_fuel_gal::text, '---'),
         coalesce(v.key_on_h::text, '---'),      coalesce(v.low_load_h::text, '---'),
         coalesce(v.medium_load_h::text, '---'), coalesce(v.high_load_h::text, '---'),
         coalesce(v.idle_h::text, '---'),        coalesce(v.working_h::text, '---'),
         coalesce(v.transport_h::text, '---'),   coalesce(v.total_hours::text, '---'),
         v.last_known_latitude, v.last_known_longitude,
         v.report_start_date, v.report_start_time, v.report_end_date, v.report_end_time,
         v.project_id, v.key
    from public.pbi_jd_utilization v
   where v.report_date = coalesce(p_day,
           (select max(r.reading_date) from fleet.daily_readings r
              join fleet.assets f on f.id = r.asset_id and f.source_code = 'deere'))
   order by v.nickname
$$;
revoke execute on function public.report_jd_utilization(date) from public, anon, authenticated;
grant execute on function public.report_jd_utilization(date) to service_role;

notify pgrst, 'reload schema';
