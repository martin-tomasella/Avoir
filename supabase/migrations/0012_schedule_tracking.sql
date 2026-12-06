-- 0012 — App v2: el seguimiento lo decide el horario asignado al activo, no el fichaje.
-- Las excepciones (feriados, ausencias, horas extra) las carga la empresa, nunca el empleado.

create table if not exists public.schedule_exception (
  id         uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.company(id) on delete cascade,
  asset_id   uuid references public.asset(id) on delete cascade,  -- null = toda la empresa (feriado)
  kind       text not null check (kind in ('holiday','absence','leave','extra')),  -- extra = suma horas
  starts_at  timestamptz not null,
  ends_at    timestamptz not null check (ends_at > starts_at),
  note       text,
  created_by uuid default auth.uid() references public.app_user(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists schedule_exception_lookup_idx on public.schedule_exception(company_id, asset_id, starts_at);
alter table public.schedule_exception enable row level security;
create policy schedule_exception_sel on public.schedule_exception for select to authenticated
  using ((select public.is_super_admin()) or company_id = (select public.current_company_id()));
create policy schedule_exception_write on public.schedule_exception for all to authenticated
  using ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin','operator')))
  with check ((select public.is_super_admin()) or (company_id = (select public.current_company_id())
         and (select public.current_user_role()) in ('admin','subadmin','operator')));

-- Ventanas de seguimiento en UTC (ayer … +7 días, hora de la empresa), ya con excepciones aplicadas.
-- assigned=false: el activo no tiene horario → la app sigue siempre (misma regla para todos).
create or replace function public.app_my_schedule() returns jsonb
  language plpgsql stable security definer set search_path = '' as $$
declare
  a uuid := private.my_app_asset();
  v_company uuid; v_tz text; v_assigned boolean; v_win jsonb;
begin
  if a is null then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  select c.id, c.timezone into v_company, v_tz
    from public.asset s join public.company c on c.id = s.company_id where s.id = a;
  v_assigned := exists (select 1 from public.asset_schedule where asset_id = a);

  with days as (
    select d::date as day
      from generate_series((now() at time zone v_tz)::date - 1, (now() at time zone v_tz)::date + 7, interval '1 day') d
  ), base as (
    select range_agg(tstzrange((day + (r->>0)::time) at time zone v_tz, (day + (r->>1)::time) at time zone v_tz)) as m
      from days
      cross join public.asset_schedule sch
      join public.work_schedule w on w.id = sch.schedule_id
      cross join lateral jsonb_array_elements(
        coalesce(w.rules -> ((array['sun','mon','tue','wed','thu','fri','sat'])[extract(dow from day)::int + 1]), '[]')) r
     where sch.asset_id = a
  ), ex as (
    select range_agg(tstzrange(e.starts_at, e.ends_at)) filter (where e.kind = 'extra') as plus,
           range_agg(tstzrange(e.starts_at, e.ends_at)) filter (where e.kind <> 'extra') as minus
      from public.schedule_exception e
     where e.company_id = v_company and (e.asset_id is null or e.asset_id = a)
       and e.ends_at > now() - interval '2 days' and e.starts_at < now() + interval '9 days'
  )
  select coalesce(jsonb_agg(jsonb_build_array(lower(x), upper(x)) order by lower(x)), '[]'::jsonb)
    into v_win
    from base, ex,
         unnest((coalesce(base.m, '{}'::tstzmultirange) + coalesce(ex.plus, '{}'::tstzmultirange))
                - coalesce(ex.minus, '{}'::tstzmultirange)) x;

  return jsonb_build_object('assigned', v_assigned or v_win <> '[]'::jsonb, 'tz', v_tz, 'windows', v_win);
end $$;
revoke execute on function public.app_my_schedule() from public, anon;
grant execute on function public.app_my_schedule() to authenticated;

-- Ingesta: la app informa cuándo empieza/termina el seguimiento y por qué.
create or replace function private.ingest(p_device uuid, p_msgs jsonb) returns jsonb
  language plpgsql security definer set search_path = '' as $$
declare
  d public.device;
  v_all int; v_valid int; v_pos int; v_evt int;
  v_st jsonb; v_st_ts timestamptz;
begin
  if p_msgs is null or jsonb_typeof(p_msgs) <> 'array' then
    raise exception 'bad_batch' using errcode = '22023';
  end if;
  v_all := jsonb_array_length(p_msgs);
  if v_all > 500 then
    raise exception 'batch_too_large' using errcode = '22023';
  end if;

  select * into d from public.device where id = p_device and active;
  if not found then
    return jsonb_build_object('unknown', true);
  end if;

  with m as (
    select e, e->>'kind' as kind, private.try_ts(e->>'ts') as ts,
           private.num(e->'lat') as lat, private.num(e->'lon') as lon
    from jsonb_array_elements(p_msgs) e
  ), v as (
    select * from m
    where ts between now() - interval '7 days' and now() + interval '5 minutes'
      and (lat is null or lat between -90 and 90)
      and (lon is null or lon between -180 and 180)
      and (   (kind = 'position' and lat is not null and lon is not null)
           or (kind = 'event' and e->>'type' in ('panic','shift_start','shift_end','sensor_temp','sensor_hum','power_cut','input',
                                                 'tracking_on','tracking_off'))
           or (kind = 'status'))
  ), p as (
    insert into public.position(company_id, device_id, asset_id, ts, geom, speed, heading, altitude, satellites, attributes)
    select d.company_id, d.id, d.asset_id, v.ts,
           public.st_setsrid(public.st_makepoint(v.lon, v.lat), 4326)::public.geography,
           private.num(v.e->'speed'), private.num(v.e->'heading'), private.num(v.e->'altitude'),
           case when private.num(v.e->'satellites') between 0 and 255 then private.num(v.e->'satellites')::smallint end,
           private.obj(v.e->'attributes')
    from v where v.kind = 'position'
    on conflict (device_id, ts) do nothing
    returning 1
  ), ev as (
    insert into public.event(company_id, device_id, asset_id, type, ts, geom, payload)
    select d.company_id, d.id, d.asset_id, v.e->>'type', v.ts,
           case when v.lat is not null and v.lon is not null
                then public.st_setsrid(public.st_makepoint(v.lon, v.lat), 4326)::public.geography end,
           private.obj(v.e->'payload')
    from v where v.kind = 'event'
    on conflict (device_id, type, ts) do nothing
    returning 1
  ), s as (
    select (v.e - 'kind' - 'ts') as st, v.ts from v where v.kind = 'status' order by v.ts desc limit 1
  )
  select (select count(*) from v), (select count(*) from p), (select count(*) from ev),
         (select st from s), (select ts from s)
    into v_valid, v_pos, v_evt, v_st, v_st_ts;

  update public.device set
    last_report_at = now(),
    status    = case when v_st is not null and (status_at is null or v_st_ts > status_at) then status || v_st else status end,
    status_at = case when v_st is not null and (status_at is null or v_st_ts > status_at) then v_st_ts else status_at end
  where id = d.id;

  return jsonb_build_object('received', v_all, 'pos', v_pos, 'evt', v_evt, 'rejected', v_all - v_valid);
end $$;
revoke execute on function private.ingest(uuid, jsonb) from public, anon, authenticated;
