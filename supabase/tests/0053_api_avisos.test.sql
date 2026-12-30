begin;
\ir fixtures.sql
insert into contactos_aviso (company_id, nombre, email, severidad_min) values
  ('00000000-0000-0000-0000-00000000000a', 'Guardia', 'g@a.com', 2), ('00000000-0000-0000-0000-00000000000b', 'Ajeno', 'g@b.com', 1);
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
create temp table k on commit drop as select api_key_create('lectura')->>'key' r, api_key_create('avisos', true)->>'key' w;
do $$ begin
  assert (select string_agg(name || can_notify, ',' order by name) from api_key) = 'avisostrue,lecturafalse';
  begin perform api_notify('00000000-0000-0000-0000-00000000000a', '{}'); assert false; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ declare a uuid := '00000000-0000-0000-0000-00000000000a'; ok jsonb := '{"producto":"theron","titulo":"Heladera a 9 °C","clave":"sensor-7","detalle":"Límite 8 °C"}'; x text; begin
  assert not (api_auth(encode(extensions.digest((select r from k), 'sha256'), 'hex'))->>'can_notify')::boolean;
  assert (api_auth(encode(extensions.digest((select w from k), 'sha256'), 'hex'))->>'can_notify')::boolean;
  assert api_notify(a, ok) = '{"contactos": 1}' and api_notify(a, ok) = '{"contactos": 0}', 'antirrebote';
  assert (select producto || '|' || email || '|' || clave from notification) = 'theron|g@a.com|theron:sensor-7';
  assert api_notify(a, ok || '{"severidad":1,"clave":"otra"}') = '{"contactos": 0}', 'el contacto pide severidad 2';
  foreach x in array array['{"producto":"avoir"}', '{"tipo":"x"}', '{"severidad":9}', '{"titulo":""}', '{"clave":null}', '{"url":"javascript:alert(1)"}'] loop
    begin perform api_notify(a, ok || x::jsonb); assert false, 'aceptó ' || x; exception when invalid_parameter_value then null; end;
  end loop;
  insert into notification (company_id, producto, tipo, severidad, titulo, clave, canal, plantilla) select a, 'theron', 'alarma', 3, 't', 'c', 'email', 'p' from generate_series(1, 200);
  begin perform api_notify(a, ok || '{"clave":"z"}'); assert false, 'tope'; exception when program_limit_exceeded then null; end;
  update company set active = false where id = a;
  assert api_auth(encode(extensions.digest((select w from k), 'sha256'), 'hex')) is null, 'empresa inactiva';
end $$;
rollback;
