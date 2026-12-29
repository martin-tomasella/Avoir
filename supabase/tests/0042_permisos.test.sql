-- 0041–0044: permisos que fallan cerrados, pánico demorado y auditoría.
begin;
\ir fixtures.sql
insert into visit (id, company_id, asset_id, status, scheduled_at) values ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000aa', 'scheduled', now());

-- Anónimo: solo public_* y ninguna tabla propia.
do $$ declare f text; n int; begin
  select string_agg(p.proname, ',' order by p.proname) into f from pg_proc p
   where p.pronamespace = 'public'::regnamespace and has_function_privilege('anon', p.oid, 'execute')
     and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e');
  assert f = 'public_branding,public_rate,public_tracking,public_visit_survey', 'anon ejecuta: ' || f;
  select count(*) into n from pg_class t where t.relnamespace = 'public'::regnamespace and t.relkind = 'r'
     and t.relname <> 'spatial_ref_sys' and has_table_privilege('anon', t.oid, 'select,insert,update,delete');
  assert n = 0, 'anon llega a tablas';
end $$;

create function pg_temp.nada(p text) returns void language plpgsql as $$
declare n int; q text; begin
  select count(*) into n from public.device; assert n = 0, p || ' lee device';
  select count(*) into n from public.asset; assert n = 0, p || ' lee asset';
  foreach q in array array['select public.visit_share_create(''00000000-0000-0000-0000-0000000000f1'')', 'select public.api_key_create(''x'')',
      'select public.webhook_create(''https://x.com'', array[''alarm.created''])', 'select public.company_branding_set(''{}'')',
      'select public.route_plan_save(''00000000-0000-0000-0000-0000000000aa'', current_date, ''{}'', ''{}'', 1, 1, ''x'', false)'] loop
    begin execute q; assert false, p || ' pudo: ' || q; exception when insufficient_privilege then null; end;
  end loop;
end $$;
grant execute on function pg_temp.nada(text) to authenticated;

-- Admin activo: todo sigue andando.
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
do $$ declare n int; begin
  select count(*) into n from public.device; assert n = 1, 'admin activo no lee';
  assert public.visit_share_create('00000000-0000-0000-0000-0000000000f1') is not null;
  perform public.api_key_create('prueba');
end $$;
-- Agente: no lee tablas, pero su app funciona.
select pg_temp.login('00000000-0000-0000-0000-0000000000a2');
select pg_temp.nada('agente');
do $$ begin
  assert (public.ingest_app('install-a', jsonb_build_array(jsonb_build_object('kind','event','type','panic','ts', now() - interval '3 hours')))->>'evt')::int = 1, 'agente no reporta';
  assert public.app_my_tasks() is not null;
  assert (select role from public.app_user where id = auth.uid()) = 'agent', 'agente no lee su perfil';
end $$;
-- Sin perfil.
select pg_temp.login(gen_random_uuid());
select pg_temp.nada('sin perfil');
reset role;
update device set model = 'X1' where id = '00000000-0000-0000-0000-0000000000da';

do $$ declare d text; begin
  select description into d from public.alarm where type = 'panic' and company_id = '00000000-0000-0000-0000-00000000000a';
  assert d like '%recibido con demora%', 'pánico demorado sin alarma';
  assert (select count(*) from public.audit_log where tabla = 'api_key' and accion = 'insert' and user_id = '00000000-0000-0000-0000-0000000000a1' and not despues ? 'key_hash') = 1, 'auditoría de clave';
  assert (select count(*) from public.audit_log where tabla = 'device' and accion = 'update') = 1, 'auditoría de equipo: solo el cambio de modelo, no cada reporte';
end $$;

-- Desactivado y empresa suspendida: nada, ni con la sesión abierta.
update app_user set active = false where id = '00000000-0000-0000-0000-0000000000a1';
select pg_temp.login('00000000-0000-0000-0000-0000000000a1');
set local role authenticated; select pg_temp.nada('desactivado'); reset role;
update app_user set active = true where id = '00000000-0000-0000-0000-0000000000a1';
update company set active = false where id = '00000000-0000-0000-0000-00000000000a';
set local role authenticated;
do $$ begin assert (select count(*) from public.device) = 0, 'empresa suspendida lee'; end $$;
reset role;
delete from company where id = '00000000-0000-0000-0000-00000000000b';  -- la auditoría no frena el borrado
rollback;
