begin;
\ir fixtures.sql
\set A '''00000000-0000-0000-0000-00000000000a'''
insert into visit (id, company_id, asset_id, scheduled_at) values
  ('00000000-0000-0000-0000-000000000e01', :A, '00000000-0000-0000-0000-0000000000aa', now()),
  ('00000000-0000-0000-0000-000000000e02', :A, null, now()),
  ('00000000-0000-0000-0000-000000000e0b', '00000000-0000-0000-0000-00000000000b', null, now());
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
do $$ declare a text := '00000000-0000-0000-0000-0000000000aa'; r jsonb; begin
  r := jsonb_build_array(jsonb_build_object('asset_id', a, 'km', 12.3, 'minutes', 80, 'visits', jsonb_build_array(
    jsonb_build_object('id', '00000000-0000-0000-0000-000000000e02', 'eta', now()), jsonb_build_object('id', '00000000-0000-0000-0000-000000000e01', 'eta', now()))));
  assert routes_save(current_date, r, false) = 2;
  assert (select asset_id::text = a and route_order = 1 from visit where id = '00000000-0000-0000-0000-000000000e02'), 'asigna y ordena';
  -- Borrador: la app todavía no ve el orden. Publicada: sí.
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
  assert (select bool_and(x->'route_order' = 'null') from jsonb_array_elements(app_my_visits()) x), 'borrador visible en la app';
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
  perform routes_save(current_date, r, true);
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a2","role":"authenticated"}', true);
  assert (select array_agg(x->>'id') from jsonb_array_elements(app_my_visits()) x) = array['00000000-0000-0000-0000-000000000e02', '00000000-0000-0000-0000-000000000e01'], 'la app recibe el orden publicado';
  begin perform routes_save(current_date, r, true); assert false, 'un agente publicó'; exception when insufficient_privilege then null; end;
  -- Ajena o ya cerrada: no publica nada.
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', true);
  begin perform routes_save(current_date, jsonb_set(r, '{0,visits,0,id}', '"00000000-0000-0000-0000-000000000e0b"'), true); assert false, 'tomó una visita de B';
  exception when object_not_in_prerequisite_state then null; end;
  begin perform routes_save(current_date, jsonb_set(r, '{0,asset_id}', '"00000000-0000-0000-0000-0000000000bb"'), true); assert false, 'asignó a una persona de B';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
