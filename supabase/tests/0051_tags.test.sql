begin;
\ir fixtures.sql
insert into geozone (id, company_id, name, geom) values ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-00000000000a', 'Depósito',
  st_geogfromtext('POLYGON((-58.40 -34.60,-58.39 -34.60,-58.39 -34.61,-58.40 -34.61,-58.40 -34.60))'));
insert into ble_tag (company_id, uid, name, critical, alert_after_days, geozone_id, last_seen_at) values
  ('00000000-0000-0000-0000-00000000000a', 'AA:01', 'Taladro 1', true, 2, '00000000-0000-0000-0000-0000000000c1', now() - interval '3 days'),
  ('00000000-0000-0000-0000-00000000000a', 'AA:10', 'Taladro 10', true, 2, null, now() - interval '3 days'),
  ('00000000-0000-0000-0000-00000000000b', 'BB:01', 'Ajeno', true, 2, null, now());
do $$ begin assert private.ble_sweep() = 2, 'dos críticos sin ver'; assert private.ble_sweep() = 0, 'no se repite'; end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
set local role authenticated;
-- 80 m afuera entra en el margen; 1 km no.
select app_ble_report(jsonb_build_array(jsonb_build_object('uid', 'aa:01', 'lat', -34.605, 'lon', -58.3891, 'ts', now() - interval '40 minutes')));
select app_ble_report(jsonb_build_array(jsonb_build_object('uid', 'aa:01', 'lat', -34.605, 'lon', -58.3795, 'ts', now() - interval '30 minutes')));
select app_ble_report(jsonb_build_array(jsonb_build_object('uid', 'aa:01', 'lat', -34.605, 'lon', -58.3790, 'ts', now() - interval '20 minutes')));
reset role;
do $$ begin
  assert (select array_agg(description::text) from alarm where type = 'asset_out_of_zone' and status <> 'closed') = array['"Taladro 1" se vio fuera de "Depósito": https://maps.google.com/?q=-34.60500,-58.37950'], 'una sola, con mapa';
  assert (select string_agg(status::text, ',' order by description collate "C") from alarm where type = 'asset_not_seen') = 'closed,active', 'ver el 1 no cierra la del 10';
end $$;
set local role authenticated;
select app_ble_report(jsonb_build_array(jsonb_build_object('uid', 'AA:01', 'lat', -34.605, 'lon', -58.395)));
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');  -- el agente no lee tablas (0042)
do $$ declare j jsonb := ble_tags_geojson(); begin
  assert jsonb_array_length(j->'features') = 1 and j->'features'->0->'properties'->>'seen_by' = 'Ana Gómez', j::text;
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000b1');
do $$ begin assert jsonb_array_length(ble_tags_geojson()->'features') = 0; end $$;
reset role;
do $$ begin assert not exists (select 1 from alarm where type = 'asset_out_of_zone' and status <> 'closed'), 'volvió y se cierra'; end $$;
rollback;
