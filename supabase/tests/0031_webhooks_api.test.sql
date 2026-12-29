begin;
\ir fixtures.sql
\set A '''00000000-0000-0000-0000-00000000000a'''
insert into position (company_id, device_id, asset_id, ts, geom) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000da', '00000000-0000-0000-0000-0000000000aa', now(), 'POINT(-58.4 -34.6)'),
  ('00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-0000000000db', '00000000-0000-0000-0000-0000000000bb', now(), 'POINT(-60 -32)');

-- Clave de cada empresa creada por su administrador: cada una ve solo lo suyo; revocada, nada.
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
create temp table k as select 'A' e, api_key_create('ERP A') j;
select pg_temp.login('00000000-0000-0000-0000-0000000000b1');
insert into k select 'B', api_key_create('ERP B');
do $$ begin
  assert (select count(*) from (select id, prefix from api_key) x) = 1, 'B ve claves de A';
  begin perform key_hash from api_key; assert false, 'el hash se puede leer'; exception when insufficient_privilege then null; end;
  begin perform api_positions_last('00000000-0000-0000-0000-00000000000a'); assert false, 'función interna expuesta'; exception when insufficient_privilege then null; end;
  begin perform api_key_revoke((select (j->>'id')::uuid from k where e = 'A')); assert false, 'B revocó la clave de A'; exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$ declare a jsonb; b jsonb; h text; begin
  h := encode(extensions.digest((select j->>'key' from k where e = 'A'), 'sha256'), 'hex');
  a := api_auth(h);
  b := api_auth(encode(extensions.digest((select j->>'key' from k where e = 'B'), 'sha256'), 'hex'));
  assert (select jsonb_agg(x->>'alias') from jsonb_array_elements(api_positions_last((a->>'company_id')::uuid)) x) = '["A-1"]';
  assert (select jsonb_agg(x->>'alias') from jsonb_array_elements(api_positions_last((b->>'company_id')::uuid)) x) = '["B-1"]';
  assert api_positions_history((b->>'company_id')::uuid, '00000000-0000-0000-0000-0000000000aa', now() - interval '1 day', now()) = '[]', 'B pidió el historial de un activo de A';
  for i in 2..60 loop a := api_auth(h); end loop;
  assert (a->>'allowed')::boolean, '60 por minuto entran';
  assert not (api_auth(h)->>'allowed')::boolean, 'el 61 no';
  update api_key set revoked_at = now() where key_hash = h;
  assert api_auth(h) is null, 'revocada';
end $$;

-- Webhook: 4 reintentos (1 min, 5 min, 30 min, 2 h), después se pausa y avisa.
insert into contactos_aviso (company_id, nombre, email) values (:A, 'Admin', 'a@a.com');
insert into webhook_subscription (id, company_id, url, events) values ('00000000-0000-0000-0000-00000000005a', :A, 'https://erp.example/avoir', '{alarm.created}');
select private.raise_alarm(:A, '00000000-0000-0000-0000-0000000000aa', null, 'geozone', 'x', now());
delete from notification;
do $$ declare d bigint; esperas interval[] := '{1 minute,5 minutes,30 minutes,2 hours}'; begin
  select id into d from webhook_delivery;
  for i in 1..5 loop
    update webhook_delivery set next_attempt_at = now();
    assert jsonb_array_length(webhook_take_due(10)) = 1, 'intento ' || i;
    perform webhook_mark(d, false, 500, 'caído');
    if i < 5 then assert (select next_attempt_at from webhook_delivery) = now() + esperas[i]; end if;
  end loop;
  assert (select status = 'dead' and attempt = 5 from webhook_delivery);
  assert not (select active from webhook_subscription);
  assert (select titulo from notification) = 'Webhook pausado', 'avisa por NC-01';
  -- Pausada: lo que quedó en cola no sale, y reenviar lo explica.
  insert into webhook_delivery (company_id, subscription_id, event, payload) select company_id, id, 'alarm.created', '{}' from webhook_subscription;
  assert jsonb_array_length(webhook_take_due(10)) = 0, 'mandó algo de una suscripción pausada';
end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
do $$ begin
  begin perform webhook_retry((select min(id) from webhook_delivery)); assert false; exception when object_not_in_prerequisite_state then null; end;
  update webhook_subscription set active = true;
  perform webhook_retry((select min(id) from webhook_delivery));
end $$;
reset role;
do $$ begin assert jsonb_array_length(webhook_take_due(10)) = 2; end $$;
rollback;
