-- 0036 — NC-03 Seguimiento para el cliente final: "en camino" de verdad, llegada automática y ETA viva.
-- "En camino" = visita programada con en_route_at. Lo marca el técnico, o solo, al alejarse de la visita anterior de su ruta.
alter table public.visit add column en_route_at timestamptz, add column eta_checked_at timestamptz;
create index visit_active_idx on public.visit (asset_id, scheduled_at) where status in ('scheduled', 'in_progress');

create or replace function public.app_visit_en_route(p_visit uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset();
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  -- Una sola a la vez: si se arrepiente y va a otra, la anterior deja de estar en camino.
  update public.visit set en_route_at = null where asset_id = a and status = 'scheduled' and en_route_at is not null and id <> p_visit;
  update public.visit set en_route_at = coalesce(en_route_at, now()), eta_checked_at = null where id = p_visit and asset_id = a and status = 'scheduled';
  if not found then raise exception 'forbidden' using errcode = '42501'; end if;
  perform private.call_function('eta-refresh');
  return jsonb_build_object('id', p_visit, 'en_route', true);
end $$;

-- Con cada posición nueva: llegó (100 m o el radio del punto) o salió hacia la próxima visita de la ruta publicada.
create or replace function private.visit_motion() returns trigger
language plpgsql security definer set search_path = '' as $$
declare v record; last record;
begin
  if new.asset_id is null or new.ts < now() - interval '10 minutes'
     or not exists (select 1 from public.visit where asset_id = new.asset_id and status = 'scheduled') then return null; end if;
  select x.id, cp.geom, cp.radius_m into v from public.visit x
    join public.client c on c.id = x.client_id join public.control_point cp on cp.id = c.control_point_id
   where x.asset_id = new.asset_id and x.status = 'scheduled' and x.en_route_at is not null limit 1;
  if v.id is not null then
    if public.st_dwithin(new.geom, v.geom, greatest(100, v.radius_m)) then
      update public.visit set status = 'in_progress', checkin_at = coalesce(checkin_at, new.ts) where id = v.id;
    end if;
    return null;
  end if;
  if exists (select 1 from public.visit where asset_id = new.asset_id and (status = 'in_progress' or (status = 'scheduled' and en_route_at is not null))) then return null; end if;
  -- Terminó una visita hace menos de 2 h y ya se alejó del lugar: va a la que sigue.
  select x.route_plan_id, x.route_order, cp.geom, cp.radius_m into last from public.visit x
    join public.route_plan rp on rp.id = x.route_plan_id and rp.published_at is not null
    join public.client c on c.id = x.client_id join public.control_point cp on cp.id = c.control_point_id
   where x.asset_id = new.asset_id and x.status = 'done' and x.checkout_at > now() - interval '2 hours' order by x.checkout_at desc limit 1;
  if last.route_plan_id is not null and not public.st_dwithin(new.geom, last.geom, greatest(150, last.radius_m + 50)) then
    update public.visit set en_route_at = new.ts, eta_checked_at = null where id = (
      select id from public.visit where route_plan_id = last.route_plan_id and asset_id = new.asset_id and status = 'scheduled'
         and route_order > last.route_order order by route_order limit 1);
    if found then perform private.call_function('eta-refresh'); end if;
  end if;
  return null;
exception when others then
  raise warning 'visit_motion: %', sqlerrm;  -- nunca frena la ingesta de posiciones
  return null;
end $$;
create trigger position_visit after insert on public.position for each row execute function private.visit_motion();

-- ETA: la calcula eta-refresh con OSRM, cada 2 minutos por visita en camino.
create or replace function public.eta_take() returns jsonb
language sql security definer set search_path = '' as $$
  with due as (
    update public.visit set eta_checked_at = now()
     where status = 'scheduled' and en_route_at > now() - interval '6 hours' and (eta_checked_at is null or eta_checked_at < now() - interval '110 seconds')
    returning id, asset_id, client_id
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', d.id, 'lat', public.st_y(p.geom::public.geometry), 'lon', public.st_x(p.geom::public.geometry),
           'to_lat', public.st_y(cp.geom::public.geometry), 'to_lon', public.st_x(cp.geom::public.geometry))), '[]')
    from due d
    left join lateral (select geom from public.position where asset_id = d.asset_id and ts > now() - interval '10 minutes' order by ts desc limit 1) p on true
    left join public.client c on c.id = d.client_id left join public.control_point cp on cp.id = c.control_point_id
$$;
create or replace function public.eta_set(p_visit uuid, p_seconds int) returns void
language sql security definer set search_path = '' as $$
  update public.visit set eta = now() + make_interval(secs => p_seconds) where id = p_visit and status = 'scheduled' and p_seconds is not null
$$;
select cron.schedule('eta-refresh', '* * * * *', $$
  select private.call_function('eta-refresh') where exists (select 1 from public.visit where status = 'scheduled' and en_route_at > now() - interval '6 hours')
$$);

-- Lo que ve el cliente final. La posición solo mientras va en camino a esa visita, nunca antes ni después.
create or replace function public.public_tracking(p_token text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when s.id is null then jsonb_build_object('found', false)
              when s.revoked_at is not null or s.expires_at < now() then jsonb_build_object('found', true, 'expired', true)
              else jsonb_build_object('found', true, 'expired', false,
                'company', co.name, 'client', c.name,
                'agent', split_part(coalesce(a.person_name, a.alias, ''), ' ', 1),
                'status', case when v.status = 'scheduled' and v.en_route_at is not null then 'en_route' else v.status end,
                'scheduled_at', v.scheduled_at, 'eta', v.eta, 'checkin_at', v.checkin_at, 'checkout_at', v.checkout_at,
                'position', case when v.status = 'scheduled' and v.en_route_at is not null and l.ts > now() - interval '30 minutes'
                                 then jsonb_build_object('lat', l.lat, 'lon', l.lon, 'ts', l.ts) end,
                'destination', case when cp.id is not null then jsonb_build_object(
                                 'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry)) end,
                'receipt', (select jsonb_build_object('ts', f.ts, 'files', f.files, 'intact', f.hash = private.form_hash(f))
                              from public.form_submission f where f.client_id = v.client_id and f.asset_id = v.asset_id
                               and v.checkin_at is not null and f.ts between v.checkin_at and coalesce(v.checkout_at, now())
                             order by f.ts desc limit 1))
         end
    from (select 1) one
    left join public.share_link s on s.token = p_token
    left join public.visit v on v.id = s.visit_id
    left join public.company co on co.id = v.company_id
    left join public.client c on c.id = v.client_id
    left join public.asset a on a.id = v.asset_id
    left join public.asset_live l on l.asset_id = v.asset_id
    left join public.control_point cp on cp.id = c.control_point_id
$$;

-- La app sabe cuál está en camino y el horario pedido.
create or replace function public.app_my_visits() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare a uuid := private.my_app_asset();
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', v.id, 'scheduled_at', v.scheduled_at, 'status', v.status, 'notes', v.notes, 'en_route', v.en_route_at is not null,
             'window_from', to_char(v.window_from, 'HH24:MI'), 'window_to', to_char(v.window_to, 'HH24:MI'),
             'route_order', case when rp.published_at is not null then v.route_order end,
             'eta', case when rp.published_at is not null or v.en_route_at is not null then v.eta end,
             'client', jsonb_build_object('id', c.id, 'name', c.name, 'address', c.address, 'phone', c.phone),
             'place', case when cp.id is not null then jsonb_build_object('name', cp.name, 'radius_m', cp.radius_m,
                 'lat', public.st_y(cp.geom::public.geometry), 'lon', public.st_x(cp.geom::public.geometry)) end)
             order by (case when rp.published_at is not null then v.route_order end) nulls last, v.scheduled_at)
      from public.visit v
      left join public.route_plan rp on rp.id = v.route_plan_id
      left join public.client c on c.id = v.client_id
      left join public.control_point cp on cp.id = c.control_point_id
     where v.asset_id = a and v.status in ('scheduled','in_progress') and v.scheduled_at < now() + interval '7 days'), '[]'::jsonb);
end $$;

revoke execute on function public.app_visit_en_route(uuid), public.eta_take(), public.eta_set(uuid, int) from public, anon, authenticated;
grant execute on function public.app_visit_en_route(uuid) to authenticated;
grant execute on function public.eta_take(), public.eta_set(uuid, int) to service_role;
revoke execute on function private.visit_motion() from public, anon, authenticated;
