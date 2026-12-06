-- 0010 — Lectura de geometrías como GeoJSON para la web (geozonas y puntos de control).
-- security invoker: respeta la RLS del usuario; además se limita a su empresa.

create or replace function public.geozones_geojson() returns jsonb
  language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object('type', 'FeatureCollection', 'features', coalesce(jsonb_agg(jsonb_build_object(
           'type', 'Feature',
           'geometry', public.st_asgeojson(g.geom::public.geometry)::jsonb,
           'properties', jsonb_build_object('id', g.id, 'name', g.name, 'active', g.active, 'rules', g.rules)
         ) order by g.name), '[]'::jsonb))
    from public.geozone g
   where g.company_id = (select public.current_company_id())
$$;
revoke execute on function public.geozones_geojson() from public, anon;
grant execute on function public.geozones_geojson() to authenticated;

create or replace function public.control_points_geojson() returns jsonb
  language sql stable security invoker set search_path = '' as $$
  select jsonb_build_object('type', 'FeatureCollection', 'features', coalesce(jsonb_agg(jsonb_build_object(
           'type', 'Feature',
           'geometry', public.st_asgeojson(c.geom::public.geometry)::jsonb,
           'properties', jsonb_build_object('id', c.id, 'name', c.name, 'type', c.type, 'radius_m', c.radius_m)
         ) order by c.name), '[]'::jsonb))
    from public.control_point c
   where c.company_id = (select public.current_company_id())
$$;
revoke execute on function public.control_points_geojson() from public, anon;
grant execute on function public.control_points_geojson() to authenticated;
