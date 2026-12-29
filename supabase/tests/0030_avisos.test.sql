begin;
\ir fixtures.sql
\set A '''00000000-0000-0000-0000-00000000000a'''
\set AA '''00000000-0000-0000-0000-0000000000aa'''

-- Franjas horarias, incluida la que cruza la medianoche.
do $$ begin
  assert private.in_window('23:30', '22:00', '06:00') and private.in_window('05:59', '22:00', '06:00');
  assert not private.in_window('12:00', '22:00', '06:00');
  assert private.in_window('23:59:40', '00:00', '23:59'), 'el último minuto del día cuenta';
  assert private.in_window('08:00', '08:00', '18:00') and not private.in_window('18:01', '08:00', '18:00');
end $$;

insert into contactos_aviso (id, company_id, nombre, telefono, email) values
  ('00000000-0000-0000-0000-0000000000c1', :A, 'Supervisor', '+5491100000001', 'sup@a.com');
insert into contactos_aviso (company_id, nombre, email, severidad_min) values (:A, 'Solo urgentes', 'urg@a.com', 3);
insert into contactos_aviso (company_id, nombre, email, tipos) values (:A, 'Solo reportes', 'rep@a.com', '{reporte}');
insert into contactos_aviso (company_id, nombre, email) values ('00000000-0000-0000-0000-00000000000b', 'De B', 'b@b.com');
-- Fuera de horario ahora mismo: la franja es de un minuto, 12 h después.
insert into contactos_aviso (company_id, nombre, email, horario_desde, horario_hasta)
select :A, 'Otro turno', 'turno@a.com', t, t from (select date_trunc('minute', now() at time zone 'America/Argentina/Buenos_Aires' + interval '12 hours')::time t) x;

-- Dos alarmas iguales en 5 minutos: un solo aviso, y solo al que corresponde.
select private.raise_alarm(:A, :AA, null, 'overspeed', '130 km/h', now());
select private.raise_alarm(:A, :AA, null, 'overspeed', '131 km/h', now());
do $$ begin
  assert (select array_agg(nombre) from notification) = array['Supervisor'], (select array_agg(nombre)::text from notification);
  assert (select canal || plantilla from notification) = 'whatsappalarma_iot';
  assert (select count(*) from net.calls where url like '%/notify-dispatch') = 1, 'despierta al despachador al instante';
end $$;
-- Otra alarma del mismo activo no queda tapada por la anterior.
select private.raise_alarm(:A, :AA, null, 'geozone', 'Salió de Depósito', now());
do $$ begin assert (select count(*) from notification where clave like 'geozone:%') = 1; end $$;

-- Pánico: ignora horario y antirrebote, también si la alarma anterior sigue abierta.
delete from notification;
insert into position (company_id, device_id, asset_id, ts, geom) values (:A, '00000000-0000-0000-0000-0000000000da', :AA, now(), 'POINT(-58.4 -34.6)');
insert into event (company_id, device_id, asset_id, type, ts) values (:A, '00000000-0000-0000-0000-0000000000da', :AA, 'panic', now());
insert into event (company_id, device_id, asset_id, type, ts) values (:A, '00000000-0000-0000-0000-0000000000da', :AA, 'panic', now() + interval '20 seconds');
do $$ begin
  assert (select count(*) from notification where nombre = 'Supervisor' and tipo = 'panico' and severidad = 3) = 2;
  assert exists (select 1 from notification where nombre = 'Otro turno'), 'el pánico ignora el horario';
  assert (select bool_and(detalle like '%-34.60000,-58.40000%') from notification), 'lleva la última posición';
  assert not exists (select 1 from notification where company_id <> '00000000-0000-0000-0000-00000000000a');
end $$;

-- WhatsApp falla → email; el historial conserva el motivo. Después Meta informa un fallo tardío.
do $$ declare v bigint; j jsonb; begin
  delete from notification where nombre <> 'Supervisor';
  j := public.notify_take(1);
  v := (j->0->>'id')::bigint;
  assert jsonb_array_length(j) = 1 and j->0->>'telefono' = '+5491100000001';
  perform public.notify_mark(v, false, null, 'número inválido');
  assert (select canal = 'email' and estado = 'pendiente' and error_whatsapp = 'número inválido' from notification where id = v);
  perform public.notify_mark(v, true, 'em_1', null);
  assert (select canal = 'email' and estado = 'enviado' and error_whatsapp is not null from notification where id = v), 'WhatsApp falló → email enviado';

  v := (public.notify_take(5)->0->>'id')::bigint;
  perform public.notify_mark(v, true, 'wamid.1', null);
  perform public.notify_wa_status('wamid.1', 'failed', '131026');
  assert (select canal = 'email' and estado = 'pendiente' from notification where id = v), 'fallo tardío también pasa a email';
  -- Fallas temporales: 3 intentos y listo.
  for i in 1..3 loop
    update notification set next_attempt_at = now() where id = v;
    assert jsonb_array_length(public.notify_take(5)) = 1;
    perform public.notify_mark(v, false, null, '503', true);
  end loop;
  assert (select estado from notification where id = v) = 'fallido';
  assert jsonb_array_length(public.notify_take(5)) = 0, 'lo fallido no se reintenta';
end $$;

-- Un error al avisar no impide registrar la alarma.
alter table notification rename to notification_x;
select private.raise_alarm(:A, :AA, null, 'patrol_incomplete', 'x', now());
do $$ begin assert exists (select 1 from alarm where type = 'patrol_incomplete'); end $$;
alter table notification_x rename to notification;

-- RLS: cada empresa lo suyo; el agente nada; anon nada.
select pg_temp.login('00000000-0000-0000-0000-0000000000b1');
set local role authenticated;
do $$ begin
  assert (select count(*) from contactos_aviso) = 1 and (select count(*) from notification) = 0;
  begin insert into contactos_aviso (company_id, nombre, email) values ('00000000-0000-0000-0000-00000000000a', 'intruso', 'x@x.com'); assert false, 'B escribió en A';
  exception when insufficient_privilege then null; end;
  begin perform notify_test('00000000-0000-0000-0000-0000000000c1'); assert false, 'B probó un contacto de A';
  exception when insufficient_privilege then null; end;
  begin perform notify_take(1); assert false, 'un usuario tomó la cola';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
set local role authenticated;
do $$ begin assert (select count(*) from contactos_aviso) = 0 and (select count(*) from notification) = 0, 'el agente ve contactos'; end $$;
reset role;
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
do $$ begin
  assert (select count(*) from contactos_aviso) = 4;
  perform notify_test('00000000-0000-0000-0000-0000000000c1');
  assert exists (select 1 from notification where titulo = 'Mensaje de prueba');
end $$;
reset role;
set local role anon;
do $$ begin
  begin perform 1 from contactos_aviso; assert false, 'anon lee contactos'; exception when insufficient_privilege then null; end;
  begin perform notify_test('00000000-0000-0000-0000-0000000000c1'); assert false; exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
