-- 0013 — App v3: la ingesta acepta pausas y pedidos de ausencia (jornada).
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
                                                 'tracking_on','tracking_off','pause_start','pause_end','absence_request'))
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
