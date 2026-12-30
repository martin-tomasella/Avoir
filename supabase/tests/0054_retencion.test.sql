-- Se borra solo lo de más de 12 meses, equipo por equipo, y nunca la última posición conocida.
begin;
\ir fixtures.sql
insert into position (company_id, device_id, asset_id, ts, geom)
select d.company_id, d.id, d.asset_id, now() - m * interval '1 month', st_makepoint(-58.4, -34.6)::geography
  from device d, unnest(case when d.company_id = '00000000-0000-0000-0000-00000000000a' then array[1, 11, 13, 20] else array[14, 15] end) m;
insert into ingest_log (company_id, device_id, source, received, pos, evt, rejected, at)
select company_id, id, 'app', 1, 0, 0, 0, now() - m * interval '1 month' from device, unnest(array[1, 13]) m;
insert into event (company_id, device_id, asset_id, type, ts) select company_id, id, asset_id, 'shift_start', now() - interval '3 years' from device;
do $$ declare e int := (select count(*) from event); begin
  assert private.retencion() = 3, 'cantidad borrada';
  assert (select count(*) from position where company_id = '00000000-0000-0000-0000-00000000000a') = 2, 'conserva 1 y 11 meses';
  assert (select max(ts) from position where company_id = '00000000-0000-0000-0000-00000000000b') = now() - interval '14 months', 'perdió la última ubicación';
  assert (select count(*) from ingest_log) = (select count(*) from device), 'registro de recepción';
  assert (select count(*) from event) = e, 'tocó eventos';
  assert private.retencion() = 0, 'segunda pasada';
end $$;
rollback;
