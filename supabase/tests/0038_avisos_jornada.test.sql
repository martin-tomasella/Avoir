begin;
\ir fixtures.sql
\set A '''00000000-0000-0000-0000-00000000000a'''
\set AA '''00000000-0000-0000-0000-0000000000aa'''
insert into contactos_aviso (company_id, nombre, email) values (:A, 'Supervisor', 's@a.com');
insert into work_schedule (id, company_id, name, rules, late_alert_min) values
  ('00000000-0000-0000-0000-0000000000e5', :A, 'Oficina', '{"mon":[["09:00","13:00"],["14:00","18:00"]],"tue":[["09:00","18:00"]]}', null);
insert into asset_schedule values (:AA, '00000000-0000-0000-0000-0000000000e5');
do $$ begin assert private.shift_sweep('2026-12-28 09:30-03') = 0, 'avisa sin que nadie lo haya prendido'; end $$;
update work_schedule set late_alert_min = 15;
do $$ begin
  assert private.shift_sweep('2026-12-28 09:10-03') = 0, 'avisó antes de la tolerancia';
  assert private.shift_sweep('2026-12-28 09:16-03') = 1;
  assert private.shift_sweep('2026-12-28 09:21-03') = 0, 'repitió';
  assert (select titulo || '|' || detalle from notification) = 'Jornada no iniciada · Ana Gómez|Tenía que empezar a las 09:00 (Oficina)', (select titulo || '|' || detalle from notification);
end $$;
insert into event (company_id, asset_id, type, ts) values (:A, :AA, 'shift_start', '2026-12-28 09:40-03');
do $$ begin
  assert private.shift_sweep('2026-12-28 09:45-03') = 0;
  assert (select status = 'closed' and resolution is not null from alarm), 'no se cerró sola al fichar';
  assert private.shift_sweep('2026-12-28 14:30-03') = 0, 'sigue en jornada: el segundo tramo no avisa';
end $$;
insert into event (company_id, asset_id, type, ts) values (:A, :AA, 'shift_end', '2026-12-28 18:00-03');
insert into schedule_exception (company_id, kind, starts_at, ends_at) values (:A, 'holiday', '2026-12-29 00:00-03', '2026-12-30 00:00-03');
do $$ begin assert private.shift_sweep('2026-12-29 10:00-03') = 0, 'avisó en feriado'; end $$;
update schedule_exception set kind = 'extra';
do $$ begin assert private.shift_sweep('2026-12-29 10:00-03') = 1, 'al día siguiente vuelve a avisar'; end $$;

-- Formularios: solo los marcados.
insert into form_template (id, company_id, name) values ('00000000-0000-0000-0000-0000000000f7', :A, 'Incidente');
insert into form_submission (company_id, template_id, asset_id) values (:A, '00000000-0000-0000-0000-0000000000f7', :AA);
do $$ begin assert not exists (select 1 from notification where titulo like 'Formulario%'); end $$;
update form_template set notify = true;
insert into form_submission (company_id, template_id, asset_id) values (:A, '00000000-0000-0000-0000-0000000000f7', :AA);
do $$ begin assert (select count(*) from notification where titulo = 'Formulario: Incidente') = 1; end $$;
rollback;
