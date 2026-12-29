begin;
\ir fixtures.sql
\set A '''00000000-0000-0000-0000-00000000000a'''
\set AA '''00000000-0000-0000-0000-0000000000aa'''
-- Vigilancia nocturna de lunes a viernes, 20:00 a 06:00, cada 30 min.
insert into lone_worker_policy (company_id, name, interval_min, start_time, end_time, days) values (:A, 'Noche', 30, '20:00', '06:00', '{1,2,3,4,5}');
do $$ declare p lone_worker_policy; a uuid := '00000000-0000-0000-0000-0000000000aa'; begin
  assert (private.lone_worker_policy_for(a, '2026-12-28 23:00-03')).name = 'Noche', 'lunes 23:00';
  p := private.lone_worker_policy_for(a, '2026-12-29 03:00-03');
  assert p.name = 'Noche', 'martes 03:00 es el turno del lunes';
  assert private.lone_worker_due(a, p, '2026-12-29 03:00-03') = '2026-12-28 20:30-03', 'el turno empezó el lunes 20:00';
  assert (private.lone_worker_policy_for(a, '2026-12-28 03:00-03')).id is null, 'lunes 03:00 sería el turno del domingo';
  assert (private.lone_worker_policy_for(a, '2027-01-02 03:00-03')).name = 'Noche', 'sábado 03:00 es el turno del viernes';
  assert (private.lone_worker_policy_for(a, '2026-12-28 12:00-03')).id is null, 'lunes mediodía';
end $$;

-- Vigía del servidor con el horario corriendo ahora: antes de los 5 min de gracia no avisa; después, una sola vez y a NC-01.
insert into contactos_aviso (company_id, nombre, email, horario_desde, horario_hasta) values (:A, 'Supervisor', 's@a.com', '00:00', '00:00');
update lone_worker_policy set interval_min = 15, days = '{1,2,3,4,5,6,7}', start_time = '00:00', end_time = '23:59';
insert into lone_worker_state values (:AA, :A, now() - interval '19 minutes 50 seconds');
do $$ begin assert private.lone_worker_sweep() = 0, 'avisó antes de tiempo'; end $$;
update lone_worker_state set last_checkin_at = now() - interval '20 minutes 1 second';
update company set timezone = 'Etc/GMT' || case when h > 0 then '-' || h when h < 0 then '+' || -h else '' end
  from (select (12 - extract(hour from now() at time zone 'UTC')::int) h) x;  -- mediodía local: lejos de la medianoche
do $$ begin
  assert private.lone_worker_sweep() = 1, 'no avisó';
  assert private.lone_worker_sweep() = 0, 'avisó dos veces';
  assert (select titulo from notification) = 'Hombre solo sin respuesta · Ana Gómez', 'la urgencia ignora el horario del contacto';
end $$;

-- Aviso del teléfono: con demora, idempotente, y solo de uno mismo.
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
set local role authenticated;
do $$ begin
  assert (app_lone_worker()->>'active')::boolean;
  assert app_lone_worker_alarm('fall_detected', -34.6, -58.4, null, now() - interval '10 minutes')->>'ok' = 'true';
  assert app_lone_worker_alarm('fall_detected', -34.6, -58.4, null, now() - interval '10 minutes')->>'ok' = 'true';
  assert app_lone_worker_checkin(-34.6, -58.4) ? 'next_due_at';
end $$;
reset role;
do $$ begin
  assert (select hits from alarm where type = 'fall_detected') = 1, 'el reintento duplicó';
  assert (select description like '%recibida con demora%' from alarm where type = 'fall_detected');
end $$;
-- El agente no cierra alarmas; el administrador sí, con comentario.
set local role authenticated;
do $$ declare n int; begin
  update alarm set status = 'closed' where type = 'fall_detected'; get diagnostics n = row_count; assert n = 0, 'el agente cerró una alarma';
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
do $$ declare n int; begin
  update alarm set status = 'attention', operator_id = auth.uid(), assigned_at = now() where type = 'fall_detected';
  update alarm set status = 'closed', closed_at = now(), resolution = 'Se tropezó, está bien' where type = 'fall_detected'; get diagnostics n = row_count; assert n = 1;
end $$;
reset role;
rollback;
