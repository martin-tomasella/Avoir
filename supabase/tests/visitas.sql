-- Dos clientes de A con visitas 1 y 2 en la ruta publicada de Ana. Lo cargan las pruebas de seguimiento.
insert into control_point (id, company_id, name, geom) values
  ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000000a', 'Uno', 'POINT(-58.400 -34.600)'),
  ('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-00000000000a', 'Dos', 'POINT(-58.450 -34.600)');
insert into client (id, company_id, name, phone, email, control_point_id) values
  ('00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-00000000000a', 'Cliente Uno', '011 15-2233-4455', null, '00000000-0000-0000-0000-0000000000f1'),
  ('00000000-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-00000000000a', 'Cliente Dos', '11 2233-4455', 'dos@x.com', '00000000-0000-0000-0000-0000000000f2');
insert into route_plan (id, company_id, asset_id, day, published_at) values ('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000aa', current_date, now());
insert into visit (id, company_id, client_id, asset_id, scheduled_at, route_order, route_plan_id) values
  ('00000000-0000-0000-0000-000000000e01', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000c1', '00000000-0000-0000-0000-0000000000aa', now(), 1, '00000000-0000-0000-0000-0000000000d1'),
  ('00000000-0000-0000-0000-000000000e02', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000c2', '00000000-0000-0000-0000-0000000000aa', now(), 2, '00000000-0000-0000-0000-0000000000d1');
create function pg_temp.en(p_lon float8, p_seg int) returns void language sql as $$
  insert into position (company_id, device_id, asset_id, ts, geom, speed) values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000da',
    '00000000-0000-0000-0000-0000000000aa', now() - interval '5 minutes' + make_interval(secs => p_seg), st_makepoint(p_lon, -34.6)::geography, 30) $$;
create function pg_temp.estado() returns text language sql as $$
  select string_agg(status || case when en_route_at is not null and status = 'scheduled' then '*' else '' end, ' ' order by route_order) from visit $$;
