-- Un admin de A no puede apuntar a personas, clientes, grupos ni puntos de B, ni al crear ni al editar. Con lo propio funciona igual.
begin;
\ir fixtures.sql
insert into client (id, company_id, name) values ('00000000-0000-0000-0000-0000000000ca', '00000000-0000-0000-0000-00000000000a', 'Cliente A'), ('00000000-0000-0000-0000-0000000000cb', '00000000-0000-0000-0000-00000000000b', 'Cliente B');
insert into "group" (id, company_id, name) values ('00000000-0000-0000-0000-00000000009b', '00000000-0000-0000-0000-00000000000b', 'Grupo B');
insert into control_point (id, company_id, name, geom) values ('00000000-0000-0000-0000-00000000007b', '00000000-0000-0000-0000-00000000000b', 'Punto B', 'POINT(-58 -34)');
do $$ begin
  assert (select count(*) from pg_trigger where tgname = 'misma_empresa') >= 15, 'faltan triggers';
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
insert into task (id, company_id, title, asset_id) values ('00000000-0000-0000-0000-0000000000ea', '00000000-0000-0000-0000-00000000000a', 'Propia', '00000000-0000-0000-0000-0000000000aa');
insert into visit (company_id, client_id, asset_id, scheduled_at) values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000ca', '00000000-0000-0000-0000-0000000000aa', now());
update task set title = 'Propia 2' where id = '00000000-0000-0000-0000-0000000000ea';
do $$ declare q text; begin
  foreach q in array array[
    $q$insert into task (company_id, title, asset_id) values ('00000000-0000-0000-0000-00000000000a', 'x', '00000000-0000-0000-0000-0000000000bb')$q$,
    $q$update task set asset_id = '00000000-0000-0000-0000-0000000000bb' where id = '00000000-0000-0000-0000-0000000000ea'$q$,
    $q$insert into visit (company_id, client_id, scheduled_at) values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000cb', now())$q$,
    $q$update asset set group_id = '00000000-0000-0000-0000-00000000009b' where id = '00000000-0000-0000-0000-0000000000aa'$q$,
    $q$insert into report_schedule (company_id, name, kind, frequency, hour, weekday, monthday, recipients, asset_id) values ('00000000-0000-0000-0000-00000000000a', 'cruzado', 'tasks', 'weekly', 8, 1, 1, array['a@b.co'], '00000000-0000-0000-0000-0000000000bb')$q$,
    $q$insert into patrol (company_id, name, points, start_time, end_time, frequency_min) values ('00000000-0000-0000-0000-00000000000a', 'Ronda', array['00000000-0000-0000-0000-00000000007b']::uuid[], '08:00', '18:00', 60)$q$] loop
    begin
      execute q;
      raise exception 'PASÓ: %', q using errcode = 'P0099';
    exception when insufficient_privilege then
      assert sqlerrm like '%de otra empresa', format('bloqueado por otra causa (%s): %s', sqlerrm, q);
    end;
  end loop;
end $$;
rollback;
