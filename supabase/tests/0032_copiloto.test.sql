begin;
\ir fixtures.sql
-- Viaje a 36 km/h (100 m cada 10 s) hacia el norte. El tercer punto llega adelantado 850 m: 340 km/h aparentes.
-- Se descartan el salto y el punto siguiente (su velocidad se midió contra la posición falsa); los km dan igual.
insert into position (company_id, device_id, asset_id, ts, geom, speed)
select '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000da', '00000000-0000-0000-0000-0000000000aa',
       now() - interval '1 hour' + n * interval '10 seconds',
       st_project('POINT(-58.4 -34.6)'::geography, n * 100 + case when n = 3 then 850 else 0 end, 0), case when n = 3 then null else 36 end
  from generate_series(0, 10) n;
-- Autopista real a 130 km/h sostenidos: no se toca.
insert into position (company_id, device_id, asset_id, ts, geom, speed)
select '00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-0000000000db', '00000000-0000-0000-0000-0000000000bb',
       now() - interval '1 hour' + n * interval '10 seconds', st_project('POINT(-60 -32)'::geography, n * 361.1, 0), 130
  from generate_series(0, 10) n;
do $$ declare r record; begin
  select * into r from private.resumen_activos('00000000-0000-0000-0000-00000000000a', now() - interval '1 day', now());
  assert r.descartadas = 2 and r.vel_max < 60 and r.km = 1.0, format('A: %s', r);
  select * into r from private.resumen_activos('00000000-0000-0000-0000-00000000000b', now() - interval '1 day', now());
  assert r.descartadas = 0 and r.vel_max between 129 and 131 and r.km = 3.6, format('B: %s', r);
end $$;

insert into client (id, company_id, name) values ('00000000-0000-0000-0000-0000000000ca', '00000000-0000-0000-0000-00000000000a', 'Kiosco Sur');
insert into visit (company_id, client_id, asset_id, scheduled_at, status) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000ca', '00000000-0000-0000-0000-0000000000aa', now() - interval '2 hours', 'scheduled'),
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000ca', '00000000-0000-0000-0000-0000000000aa', now() - interval '3 hours', 'done');
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
do $$ declare d jsonb := copiloto_datos(now() - interval '1 day', now()); begin
  assert jsonb_array_length(d->'activos') = 1 and d->'activos'->0->>'nombre' = 'Ana Gómez', 'solo su empresa';
  assert d->'visitas'->>'planificadas' = '2' and d->'visitas'->>'realizadas' = '1' and d->'visitas'->'sin_cerrar'->0->>'cliente' = 'Kiosco Sur';
  assert (select count(*) from flota_resumen(now() - interval '1 day', now())) = 1;
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
do $$ begin begin perform copiloto_datos(now() - interval '1 day', now()); assert false, 'el agente ve toda la empresa'; exception when insufficient_privilege then null; end; end $$;
reset role;

-- Resumen diario: una sola vez, a las 8 locales. Se corre la zona horaria para que "ahora" sean las 8.
insert into contactos_aviso (company_id, nombre, email) values ('00000000-0000-0000-0000-00000000000a', 'Gerencia', 'g@a.com');
do $$ declare h int := (8 - extract(hour from now() at time zone 'UTC')::int + 36) % 24 - 12; begin
  update company set timezone = 'Etc/GMT' || case when h > 0 then '-' || h when h < 0 then '+' || -h else '' end;
  assert private.resumen_diario() = 1, 'no salió a las 8';
  assert private.resumen_diario() = 0, 'salió dos veces';
  assert (select titulo like 'Resumen de ayer%' and detalle like '%visitas % de %' from notification), (select detalle from notification);
  update company set timezone = 'Etc/GMT' || case when h - 1 > 0 then '-' || h - 1 when h - 1 < 0 then '+' || 1 - h else '' end;
  update notification set clave = 'x';
  assert private.resumen_diario() = 0, 'salió a otra hora';
end $$;
rollback;
