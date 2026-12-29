begin;
\ir fixtures.sql
\set A '''00000000-0000-0000-0000-00000000000a'''
insert into control_point (id, company_id, name, geom, tag_uid)
select ('00000000-0000-0000-0000-00000000050' || n)::uuid, :A, 'P' || n, st_makepoint(-58.40 - n * 0.01, -34.6)::geography, 'tag' || n from generate_series(1, 5) n;
insert into patrol (id, company_id, name, points) select '00000000-0000-0000-0000-0000000005ff', :A, 'Perímetro', array_agg(id order by name) from control_point;
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
set local role authenticated;
create temp table t as select app_patrol_start('00000000-0000-0000-0000-0000000005ff') run;
do $$ declare r uuid := (select run from t); p text := '00000000-0000-0000-0000-00000000050'; j jsonb; begin
  j := app_patrol_check(r, (p || 1)::uuid, 'qr', 'avoir:cp:tag1', -34.6, -58.4133);  -- a ~300 m
  assert not (j->>'ok')::boolean and (j->>'distance_m')::int between 290 and 320, 'QR a 300 m: ' || j;
  assert not (app_patrol_check(r, (p || 1)::uuid, 'nfc', 'tag2', -34.6, -58.41)->>'ok')::boolean, 'tag de otro punto';
  for n in 1..4 loop
    assert (app_patrol_check(r, (p || n)::uuid, case when n = 1 then 'nfc' else 'qr' end, 'avoir:cp:tag' || n, -34.6, -58.40 - n * 0.01)->>'ok')::boolean, 'punto ' || n;
  end loop;
  assert (app_patrol_note(r, (p || 2)::uuid, ' Portón abierto ')->>'ok')::boolean;
  assert not (app_patrol_note(r, (p || 5)::uuid, 'x')->>'ok')::boolean, 'novedad en un punto sin marcar';
  assert app_patrol_finish(r)->>'status' = 'incomplete';
  begin perform patrol_report(now() - interval '1 day', now()); assert false, 'el agente ve el reporte'; exception when insufficient_privilege then null; end;
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
do $$ declare j jsonb := patrol_report(now() - interval '1 day', now() + interval '1 minute'); begin
  assert (select description from alarm where type = 'patrol_incomplete') = 'Ronda "Perímetro" incompleta: faltaron P5', 'alerta del punto salteado';
  assert j->'resumen'->0->>'persona' = 'Ana Gómez' and (j->'resumen'->0->>'marcados')::numeric / (j->'resumen'->0->>'esperados')::numeric = 0.8, j::text;
  assert j->'salteados'->0->>'punto' = 'P5' and j->'novedades'->0->>'nota' = 'Portón abierto';
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000b1');
do $$ begin assert patrol_report(now() - interval '1 day', now() + interval '1 minute')->'resumen' = '[]', 'B ve rondas de A'; end $$;
reset role;

-- Ronda nocturna no iniciada: se corre la zona para que ahora sean las 03:xx de una ronda de 22:00 a 06:00 cada hora.
update patrol_run set started_at = now() - interval '2 days';
update patrol set start_time = '22:00', end_time = '06:00', frequency_min = 60, tolerance_min = 15;
update company set timezone = 'Etc/GMT' || case when h > 0 then '-' || h when h < 0 then '+' || -h else '' end
  from (select ((3 - extract(hour from now() at time zone 'UTC')::int + 36) % 24) - 12 h) x;
do $$ begin
  assert private.patrol_sweep() = 1, 'no avisa de noche';
  assert exists (select 1 from alarm where type = 'patrol_not_started');
  assert private.patrol_sweep() = 0;
end $$;
rollback;
