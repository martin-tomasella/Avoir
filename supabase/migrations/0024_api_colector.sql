-- FV-01 — Avoir como colector propio de FlotaVisor: la API pública suma atributos del equipo,
-- historial de posiciones y eventos. FlotaVisor se conecta con una clave av_live_ de la empresa.
-- Más: el uid de los beacons BLE se compara sin distinguir mayúsculas.

create or replace function public.api_positions_last(p_company uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('asset_id', l.asset_id, 'alias', l.alias, 'person_name', l.person_name,
           'ts', l.ts, 'lat', l.lat, 'lon', l.lon, 'speed', l.speed, 'attributes', l.attributes) order by l.alias), '[]')
    from public.asset_live l
   where l.company_id = p_company and l.ts is not null
$$;

-- Historial de un activo (máx. 7 días y 5000 puntos por pedido).
create or replace function public.api_positions_history(p_company uuid, p_asset uuid, p_from timestamptz, p_to timestamptz) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('ts', p.ts, 'lat', public.st_y(p.geom::public.geometry), 'lon', public.st_x(p.geom::public.geometry),
           'speed', p.speed, 'heading', p.heading, 'attributes', p.attributes) order by p.ts), '[]')
    from (select * from public.position
           where company_id = p_company and asset_id = p_asset
             and ts >= greatest(p_from, p_to - interval '7 days') and ts <= p_to
           order by ts limit 5000) p
$$;

create or replace function public.api_events(p_company uuid, p_since timestamptz) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'asset_id', e.asset_id, 'type', e.type, 'ts', e.ts,
           'lat', public.st_y(e.geom::public.geometry), 'lon', public.st_x(e.geom::public.geometry), 'payload', e.payload) order by e.ts), '[]')
    from (select * from public.event where company_id = p_company and ts >= p_since order by ts limit 1000) e
$$;

revoke execute on function public.api_positions_history(uuid, uuid, timestamptz, timestamptz), public.api_events(uuid, timestamptz) from public, anon, authenticated;
grant execute on function public.api_positions_history(uuid, uuid, timestamptz, timestamptz), public.api_events(uuid, timestamptz) to service_role;

create unique index if not exists ble_tag_uid_ci on public.ble_tag (company_id, upper(uid));
create or replace function public.app_ble_tags() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(upper(t.uid)), '[]') from public.ble_tag t
   where t.company_id = (select company_id from public.asset where id = private.my_app_asset())
$$;
create or replace function public.app_ble_report(p_rows jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); c uuid; r jsonb; t public.ble_tag; ts timestamptz; g public.geography; n int := 0;
begin
  if a is null then raise exception 'forbidden' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 200 then raise exception 'máximo 200' using errcode = '22023'; end if;
  select company_id into c from public.asset where id = a;
  for r in select * from jsonb_array_elements(p_rows) loop
    select * into t from public.ble_tag where company_id = c and upper(uid) = upper(r->>'uid');
    continue when t.id is null;
    ts := least(coalesce(private.try_ts(r->>'ts'), now()), now());
    g := case when r ? 'lat' then public.st_setsrid(public.st_makepoint((r->>'lon')::float8, (r->>'lat')::float8), 4326)::public.geography end;
    continue when t.last_seen_at is not null and ts < t.last_seen_at + interval '5 minutes';
    insert into public.ble_sighting (company_id, tag_id, seen_by, ts, geom, rssi) values (c, t.id, a, ts, g, (r->>'rssi')::int);
    update public.ble_tag set last_seen_at = ts, last_geom = coalesce(g, last_geom), last_seen_by = a where id = t.id;
    update public.alarm set status = 'closed', closed_at = now()
     where company_id = c and type = 'asset_not_seen' and status <> 'closed' and description like '%' || t.name || '%';
    n := n + 1;
  end loop;
  return n;
end $$;
