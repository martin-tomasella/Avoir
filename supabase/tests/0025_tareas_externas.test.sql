begin;
\ir fixtures.sql
\set A '''00000000-0000-0000-0000-00000000000a'''
insert into webhook_subscription (company_id, url, events) values (:A, 'https://theron.example/avoir', '{task.assigned,task.started,task.paused,task.completed,task.cancelled}');

-- Alta por external_ref (la usa POST /v1/tasks): asignada al agente de A, y un activo de B no se acepta.
do $$ declare t jsonb; begin
  t := api_task_upsert('00000000-0000-0000-0000-00000000000a', '{"external_ref":"theron-it:1","title":"Proyector","asset_id":"00000000-0000-0000-0000-0000000000aa"}');
  assert t->>'status' = 'assigned', 'alta asignada';
  assert api_task_upsert('00000000-0000-0000-0000-00000000000a', '{"external_ref":"theron-it:1","title":"Proyector aula 3"}')->>'task_id' = t->>'task_id', 'mismo external_ref, misma tarea';
  begin perform api_task_upsert('00000000-0000-0000-0000-00000000000a', '{"external_ref":"theron-it:2","asset_id":"00000000-0000-0000-0000-0000000000bb"}'); assert false, 'aceptó un activo de B';
  exception when invalid_parameter_value then null; end;
end $$;

-- App: iniciar, pausar, retomar, finalizar = dos tramos; la app ve 'paused' mientras está pausada.
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
set local role authenticated;
do $$ declare v_id uuid := (select (x->>'id')::uuid from jsonb_array_elements(app_my_tasks()) x where x->>'title' = 'Proyector aula 3'); begin
  perform app_task_set_status(v_id, 'in_progress', '2026-12-29T10:00:00-03');
  perform app_task_set_status(v_id, 'paused', '2026-12-29T11:00:00-03');
  assert (select x->>'status' from jsonb_array_elements(app_my_tasks()) x where (x->>'id')::uuid = v_id) = 'paused', 'no figura pausada';
  perform app_task_set_status(v_id, 'in_progress', '2026-12-29T14:00:00-03');
  perform app_task_set_status(v_id, 'done', '2026-12-29T15:30:00-03', 'listo');
  begin perform api_task_upsert('00000000-0000-0000-0000-00000000000a', '{"external_ref":"x"}'); assert false, 'la API interna quedó expuesta';
  exception when insufficient_privilege then null; end;
end $$;
reset role;

do $$ begin
  -- Se mira sin rol: un agente no lee las tablas (0042).
  assert (select count(*) from task_time_entry where task_id = (select id from task where external_ref = 'theron-it:1')) = 2, 'tramos';
  assert (select sum(ended_at - started_at) from task_time_entry where task_id = (select id from task where external_ref = 'theron-it:1')) = interval '2 hours 30 minutes', 'horas';
  assert (select array_agg(event order by id) from webhook_delivery) = '{task.assigned,task.started,task.paused,task.started,task.completed}', 'eventos';
  assert (select jsonb_array_length(payload->'data'->'entries') from webhook_delivery where event = 'task.completed') = 2, 'task.completed sin tramos';
  assert (select payload->'data'->>'external_ref' from webhook_delivery where event = 'task.completed') = 'theron-it:1';
end $$;
rollback;
