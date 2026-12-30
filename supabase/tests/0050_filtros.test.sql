begin;
\ir fixtures.sql
insert into "group" (id, company_id, name) values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000000a', 'Zona Norte'), ('00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-00000000000a', 'Vacío');
update asset set group_id = '00000000-0000-0000-0000-0000000000f1' where id = '00000000-0000-0000-0000-0000000000aa';
insert into asset (id, company_id, alias) values ('00000000-0000-0000-0000-0000000000ab', '00000000-0000-0000-0000-00000000000a', 'A-2');
insert into visit (company_id, asset_id, scheduled_at) select '00000000-0000-0000-0000-00000000000a', x::uuid, now() - interval '1 hour' from unnest(array['00000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-0000000000ab', null]) x;
alter table report_schedule disable trigger misma_empresa;  -- '5 ajeno' ya no se puede cargar (0055): igual el reporte tiene que salir vacío
insert into report_schedule (company_id, name, kind, frequency, recipients, asset_id, group_id, run_requested_at) values
  ('00000000-0000-0000-0000-00000000000a', '1 todos', 'visits', 'daily', '{g@a.com}', null, null, now()),
  ('00000000-0000-0000-0000-00000000000a', '2 persona', 'visits', 'daily', '{g@a.com}', '00000000-0000-0000-0000-0000000000ab', null, now()),
  ('00000000-0000-0000-0000-00000000000a', '3 grupo', 'visits', 'daily', '{g@a.com}', null, '00000000-0000-0000-0000-0000000000f1', now()),
  ('00000000-0000-0000-0000-00000000000a', '4 vacío', 'visits', 'daily', '{g@a.com}', null, '00000000-0000-0000-0000-0000000000f2', now()),
  ('00000000-0000-0000-0000-00000000000a', '5 ajeno', 'visits', 'daily', '{g@a.com}', '00000000-0000-0000-0000-0000000000bb', null, now());
alter table report_schedule enable trigger misma_empresa;
do $$ declare r text; k text; begin
  select string_agg(jsonb_array_length(report_rows((d->>'company_id')::uuid, d->>'kind', now() - interval '1 day', now(), a)) || coalesce('/' || (d->>'filter'), ''), ' ' order by d->>'name'),
         string_agg(jsonb_array_length(report_km((d->>'company_id')::uuid, now() - interval '1 day', now(), a))::text, ' ' order by d->>'name') into r, k
    from (select d, case when jsonb_typeof(d->'assets') = 'array' then array(select jsonb_array_elements_text(d->'assets')::uuid) end a from jsonb_array_elements(report_due()) d) x;
  assert r = '3 1/A-2 1/Zona Norte 0/Vacío 0', r;
  assert k = '2 1 1 0 0', k;
  begin update report_schedule set asset_id = '00000000-0000-0000-0000-0000000000aa', group_id = '00000000-0000-0000-0000-0000000000f1'; assert false; exception when check_violation then null; end;
end $$;
delete from "group" where id = '00000000-0000-0000-0000-0000000000f1';
do $$ begin assert (select count(*) from report_schedule) = 4, 'sin grupo no puede quedar mandando todo'; end $$;
rollback;
