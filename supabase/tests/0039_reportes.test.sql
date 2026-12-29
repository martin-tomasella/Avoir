begin;
\ir fixtures.sql
insert into report_schedule (id, company_id, name, kind, frequency, hour, weekday, recipients, last_run_at) values
  ('00000000-0000-0000-0000-0000000000e9', '00000000-0000-0000-0000-00000000000a', 'Km semanales', 'km', 'weekly', 8,
   extract(isodow from now() at time zone 'America/Argentina/Buenos_Aires' + interval '1 day'), '{g@a.com,+5491122334455}', now());
do $$ begin assert report_due() = '[]', 'no le toca hoy'; end $$;
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
select report_run_now('00000000-0000-0000-0000-0000000000e9');
select pg_temp.login('00000000-0000-0000-0000-0000000000b1');
do $$ begin begin perform report_run_now('00000000-0000-0000-0000-0000000000e9'); assert false, 'B disparó un reporte de A'; exception when insufficient_privilege then null; end;
  begin perform report_file('00000000-0000-0000-0000-0000000000e9', 'pdf'); assert false; exception when insufficient_privilege then null; end; end $$;
reset role;
do $$ declare j jsonb := report_due(); r uuid; begin
  assert jsonb_array_length(j) = 1 and (j->0->>'manual')::boolean, 'enviar ahora, aunque hoy no le toque';
  assert (select hour from report_schedule) = 8, 'le cambió la hora a la programación';
  assert jsonb_array_length(report_km('00000000-0000-0000-0000-00000000000a', now() - interval '7 days', now())) = 1;
  insert into report_run (company_id, schedule_id, kind, period_from, period_to, rows, file_pdf, file_xlsx)
  values ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000e9', 'km', now() - interval '7 days', now(), 3, 'a.pdf', 'a.xlsx') returning id into r;
  assert report_deliver(r) = 2;
  assert (select array_agg(canal order by canal) from notification) = '{email,whatsapp}' and (select bool_and(length(detalle) < 500 and detalle like '%f=xlsx%') from notification);
  assert report_file(r, 'pdf') = 'a.pdf' and report_file(r, 'otro') is null;
  update report_run set created_at = now() - interval '8 days';
  assert report_file(r, 'pdf') is null, 'link vencido';
end $$;
rollback;
