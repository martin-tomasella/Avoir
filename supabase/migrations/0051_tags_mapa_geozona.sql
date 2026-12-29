-- 0051 — AV-05: tags BLE en el mapa y alarma cuando un activo aparece fuera de su geozona.
alter table public.ble_tag add column geozone_id uuid references public.geozone on delete set null;  -- null = sin control de zona

create or replace function public.ble_tags_geojson() returns jsonb
language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object('type', 'FeatureCollection', 'features', coalesce(jsonb_agg(jsonb_build_object(
           'type', 'Feature',
           'geometry', public.st_asgeojson(t.last_geom::public.geometry)::jsonb,
           'properties', jsonb_build_object('id', t.id, 'name', t.name, 'last_seen_at', t.last_seen_at,
             'seen_by', (select coalesce(a.person_name, a.alias) from public.asset a where a.id = t.last_seen_by))
         ) order by t.name), '[]'::jsonb))
    from public.ble_tag t
   where t.company_id = (select public.current_company_id()) and t.last_geom is not null
$$;

create or replace function private.alarm_label(p_type text) returns text
language sql immutable set search_path = '' as $$
  select case p_type when 'panic' then 'Pánico' when 'silent_panic' then 'Pánico silencioso'
    when 'lone_worker_timeout' then 'Hombre solo sin respuesta' when 'fall_detected' then 'Posible caída'
    when 'overspeed' then 'Exceso de velocidad' when 'geozone' then 'Geozona' when 'patrol_incomplete' then 'Ronda incompleta'
    when 'patrol_not_started' then 'Ronda no iniciada' when 'asset_not_seen' then 'Activo no visto'
    when 'asset_out_of_zone' then 'Activo fuera de zona'
    when 'shift_not_started' then 'Jornada no iniciada' else 'Alarma' end
$$;

-- Los nombres se comparan con las comillas: antes "Taladro 1" cerraba o tapaba la alarma de "Taladro 10".
create or replace function public.app_ble_report(p_rows jsonb) returns int
language plpgsql security definer set search_path = '' as $$
declare a uuid := private.my_app_asset(); c uuid; r jsonb; t public.ble_tag; ts timestamptz; g public.geography; n int := 0;
  z public.geozone; afuera boolean;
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
     where company_id = c and type = 'asset_not_seen' and status <> 'closed' and starts_with(description, '"' || t.name || '"');

    select * into z from public.geozone where id = t.geozone_id and company_id = c and active;
    if z.id is not null and g is not null then
      -- 100 m de margen: la posición es la del teléfono que lo vio (alcance del beacon + error del GPS).
      afuera := not public.st_dwithin(z.geom, g, 100);
      if not afuera then
        update public.alarm set status = 'closed', closed_at = now(), resolution = 'Volvió a su geozona'
         where company_id = c and type = 'asset_out_of_zone' and status <> 'closed' and starts_with(description, '"' || t.name || '"');
      elsif not exists (select 1 from public.alarm where company_id = c and type = 'asset_out_of_zone' and status <> 'closed'
                           and starts_with(description, '"' || t.name || '"')) then
        perform private.raise_alarm(c, null, null, 'asset_out_of_zone',
          format('"%s" se vio fuera de "%s": https://maps.google.com/?q=%s,%s', t.name, z.name,
                 round((r->>'lat')::numeric, 5), round((r->>'lon')::numeric, 5)), ts);
      end if;
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

create or replace function private.ble_sweep() returns int
language plpgsql security definer set search_path = '' as $$
declare t record; n int := 0;
begin
  for t in select * from public.ble_tag where critical
             and coalesce(last_seen_at, created_at) < now() - make_interval(days => alert_after_days) loop
    continue when exists (select 1 from public.alarm where company_id = t.company_id and type = 'asset_not_seen'
                            and status <> 'closed' and starts_with(description, '"' || t.name || '"'));
    perform private.raise_alarm(t.company_id, null, null, 'asset_not_seen',
      format('"%s" no se ve hace más de %s días (último: %s)', t.name, t.alert_after_days,
             coalesce(to_char(t.last_seen_at at time zone 'America/Argentina/Buenos_Aires', 'DD/MM HH24:MI'), 'nunca')), now());
    n := n + 1;
  end loop;
  return n;
end $$;

revoke execute on function public.ble_tags_geojson(), public.app_ble_report(jsonb) from public, anon;
grant execute on function public.ble_tags_geojson(), public.app_ble_report(jsonb) to authenticated;
revoke execute on function private.alarm_label(text), private.ble_sweep() from public, anon, authenticated;
