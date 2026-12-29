begin;
\ir fixtures.sql
\ir visitas.sql
insert into share_link (company_id, visit_id, token) values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-000000000e01', 'tok1');
select pg_temp.en(-58.300, 0);
do $$ begin
  assert pg_temp.estado() = 'scheduled scheduled', 'nada se activa solo antes de la primera visita';
  assert public_tracking('tok1')->'position' = 'null', 'el link muestra dónde está el técnico antes de salir';
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
set local role authenticated;
select app_visit_en_route('00000000-0000-0000-0000-000000000e01');
do $$ begin assert (select (x->>'en_route')::boolean from jsonb_array_elements(app_my_visits()) x limit 1); end $$;
reset role;
do $$ declare j jsonb; begin
  j := eta_take();
  assert jsonb_array_length(j) = 1 and (j->0->>'lon')::numeric = -58.3 and (j->0->>'to_lon')::numeric = -58.4, j::text;
  assert eta_take() = '[]', 'no recalcula antes de 2 minutos';
  perform eta_set('00000000-0000-0000-0000-000000000e01', 900);
  j := public_tracking('tok1');
  assert j->>'status' = 'en_route' and (j->'position'->>'lon')::numeric = -58.3 and (j->>'eta')::timestamptz = now() + interval '15 minutes';
  assert j->>'agent' = 'Ana', 'sin apellido';
  assert exists (select 1 from net.calls where url like '%/eta-refresh');
end $$;
select pg_temp.en(-58.4005, 60);  -- a 46 m
do $$ begin
  assert pg_temp.estado() = 'in_progress scheduled', pg_temp.estado();
  assert public_tracking('tok1')->'position' = 'null', 'al llegar deja de mostrar la posición';
end $$;
update visit set status = 'done', checkout_at = now() where route_order = 1;
select pg_temp.en(-58.4005, 120);
do $$ begin assert pg_temp.estado() = 'done scheduled', 'sigue en el lugar: todavía no salió'; end $$;
select pg_temp.en(-58.410, 180);  -- a 900 m
do $$ begin assert pg_temp.estado() = 'done scheduled*', 'salió hacia la próxima: ' || pg_temp.estado(); end $$;
select pg_temp.en(-58.4501, 240);
do $$ begin assert pg_temp.estado() = 'done in_progress'; end $$;
-- Vencido o inventado: nada. Otra persona no marca visitas ajenas.
update share_link set expires_at = now() - interval '1 second';
do $$ begin
  assert public_tracking('tok1') = '{"found": true, "expired": true}' and public_tracking('inventado') = '{"found": false}';
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000b2');
set local role authenticated;
do $$ begin begin perform app_visit_en_route('00000000-0000-0000-0000-000000000e02'); assert false; exception when insufficient_privilege then null; end; end $$;
reset role;
rollback;
